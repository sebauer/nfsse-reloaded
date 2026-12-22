## Reimagined, smooth terrain (Reloaded only, EXPERIMENTAL; with --reimagined, own switch: panel "Smooth terrain",
## --nosmooth; docs/GRAPHICS.md "Reimagined"): the game's terrain is flat-shaded, every polygon of a slope its own
## facet. Here the terrain meshes get smooth NORMALS: at every corner the mean of the faces meeting there (of all
## strips and chunks: the meshes are welded by position), but only of faces within ANGLE degrees of the corner's own
## face, so real creases stay creases (cliff breaks, walls, kerbs, the foot of an embankment). The road itself (the
## table's class "asphalt") is left out altogether: it stays flat and its edge sharp.
## Only normals: no vertex moves. Everything that goes by positions is untouched: the virtual road and its walls
## (physics, from the road data anyway), TrackSurfaces (reads the glb file), skid marks, shadows' shapes, the places
## of props, grass and rocks. The meshes in the glb's cache are not changed either: each terrain node gets a copy of
## its mesh with the new normals (kept on the mesh as meta "reimagined_smooth" for the next load), so with the switch off
## the game's own meshes are drawn.
##
## main.gd keeps one instance (`reimagined_smooth`): apply() after the Reimagined materials and the sea, before the grass
## (which takes the ground's normal from the mesh).
class_name ReimaginedSmooth
extends RefCounted

const ANGLE := 38.0              # degrees: faces further apart than this do not smooth into each other
const WELD := 0.02               # m: corners closer than this are the same point

var enabled := true              # the panel's "Smooth terrain" (--nosmooth)
var smoothed := 0                # terrain meshes drawn with smooth normals on the current track

func _init() -> void:
	enabled = not "--nosmooth" in OS.get_cmdline_user_args()

func apply(reimagined: ReimaginedMaterial, model: Node3D, track: String) -> void:
	smoothed = 0
	if not (reimagined.enabled and reimagined.active and enabled): return
	var mats: Dictionary = ReimaginedMaterial.load_table(track).get("materials", {})
	var todo: Array[MeshInstance3D] = []; var fresh := false
	var stack: Array[Node] = [model]
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		stack.append_array(nd.get_children())
		var mi := nd as MeshInstance3D
		if mi == null or mi.mesh == null or not str(mi.name).begins_with("terrain_chunk_"): continue
		if "fence" in str(mi.name) or mi.layers == 0 or mi.mesh.get_surface_count() != 1: continue
		var m := mi.mesh.surface_get_material(0)
		if m == null or str((mats.get(m.resource_name, {}) as Dictionary).get("class", "")) == "asphalt": continue
		todo.append(mi)
		fresh = fresh or not mi.mesh.has_meta("reimagined_smooth")
	if fresh:
		# working the normals out takes 1.5 s on CL1: kept in user://reimagined_cache/ per track, glb file and ANGLE
		var glb := "res://tracks/%s/%s.glb" % [track, track]
		var path := "user://reimagined_cache/smooth_%s_%d_%d.bin" % [track, FileAccess.get_modified_time(glb), int(ANGLE * 10.0)]
		var cached: Variant = bytes_to_var(FileAccess.get_file_as_bytes(path)) if FileAccess.file_exists(path) else null
		if cached is Dictionary and _from_cache(todo, cached): pass
		else:
			var made := _compute(todo)
			DirAccess.make_dir_recursive_absolute("user://reimagined_cache")
			var f := FileAccess.open(path, FileAccess.WRITE)
			if f != null: f.store_buffer(var_to_bytes(made))
	for mi in todo:
		if not mi.mesh.has_meta("reimagined_smooth"): continue
		var sm: ArrayMesh = mi.mesh.get_meta("reimagined_smooth")
		sm.surface_set_material(0, mi.mesh.surface_get_material(0))       # this load's material (variant, look)
		mi.mesh = sm
		smoothed += 1

## The smooth copies from cached normals ({node name: normals}); false if they do not fit the meshes.
func _from_cache(mis: Array[MeshInstance3D], cached: Dictionary) -> bool:
	for mi in mis:
		if not cached.has(str(mi.name)): return false
	for mi in mis:
		var arr := mi.mesh.surface_get_arrays(0)
		var n: PackedVector3Array = cached[str(mi.name)]
		if n.size() != (arr[Mesh.ARRAY_NORMAL] as PackedVector3Array).size(): return false
		arr[Mesh.ARRAY_NORMAL] = n
		var sm := ArrayMesh.new()
		sm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		sm.resource_name = mi.mesh.resource_name
		mi.mesh.set_meta("reimagined_smooth", sm)
	return true

## The smooth copies of the meshes of `mis` (meta "reimagined_smooth" on each mesh). Returns {node name: normals}.
func _compute(mis: Array[MeshInstance3D]) -> Dictionary:
	var made := {}
	var cos_max := cos(deg_to_rad(ANGLE))
	var at := {}                 # welded corner -> PackedVector3Array of the area-weighted normals of its faces
	var data := []
	for mi in mis:
		var arr := mi.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var nr: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
		var g := mi.global_transform
		var wv := PackedVector3Array(); wv.resize(v.size())
		for i in v.size(): wv[i] = g * v[i]
		for t in range(0, idx.size() - 2, 3):
			var fn := (wv[idx[t + 1]] - wv[idx[t]]).cross(wv[idx[t + 2]] - wv[idx[t]])
			if fn.dot(g.basis * nr[idx[t]]) < 0.0: fn = -fn             # the converter's side (its faces are inside out)
			for k in 3:
				var key := Vector3i((wv[idx[t + k]] / WELD).round())
				var l: PackedVector3Array = at.get(key, PackedVector3Array())
				l.append(fn); at[key] = l
		data.append([mi, arr, wv, g])
	for d: Array in data:
		var mi: MeshInstance3D = d[0]; var arr: Array = d[1]; var wv: PackedVector3Array = d[2]; var g: Transform3D = d[3]
		var nr: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var out := PackedVector3Array(); out.resize(nr.size())
		var inv := g.basis.inverse()
		for i in nr.size():
			var own := (g.basis * nr[i]).normalized()
			var sum := Vector3.ZERO
			for fn: Vector3 in at.get(Vector3i((wv[i] / WELD).round()), PackedVector3Array()):
				if fn.normalized().dot(own) >= cos_max: sum += fn
			out[i] = (inv * sum).normalized() if sum.length() > 1e-9 else nr[i]
		var na := arr.duplicate(); na[Mesh.ARRAY_NORMAL] = out
		var sm := ArrayMesh.new()
		sm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, na)
		sm.resource_name = mi.mesh.resource_name
		mi.mesh.set_meta("reimagined_smooth", sm)
		made[str(mi.name)] = out
	return made

## Game panel, below Reimagined's rows: "Smooth terrain" (default on, --nosmooth); reloads the track.
func add_control(box: VBoxContainer, reimagined: ReimaginedMaterial, reload: Callable) -> void:
	var cb := CheckBox.new(); cb.text = "Smooth terrain"; cb.focus_mode = Control.FOCUS_NONE
	for k in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]: cb.add_theme_color_override(k, Color(1, 0.85, 0.3))
	cb.button_pressed = enabled
	cb.tooltip_text = "Reimagined: smooth shading over the slopes' polygons (normals only, nothing moves);\ncliff breaks, walls and the road's edge stay sharp. Off: the game's facets. Reloads the track."
	cb.toggled.connect(func(on: bool) -> void:
		enabled = on
		if reimagined.enabled: reload.call())
	box.add_child(cb)
