extends SceneTree
# main.gd: a knocked prop is drawn lying flat, and stands again after a reset.
# Needs the track: Godot --headless --path sandbox -s res://verify/main_props.gd -- --track=AL1
var main: Node
var f := 0
func _initialize() -> void:
	var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
	main = sc.instantiate()
	root.add_child(main)
func _process(_d: float) -> bool:
	f += 1
	if f == 5:
		var road: TrackRoad = main.get("road")
		print("road ", road != null, " prop meshes ", (main.get("prop_meshes") as Dictionary).size())
		if road == null or (main.get("prop_meshes") as Dictionary).is_empty():
			print("no track loaded: run with -- --track=AL1")
			return true
		road.knocked[0] = 1
	if f == 7:
		var nd: Node3D = (main.get("prop_meshes") as Dictionary)[0][0]
		print("prop 0 knocked: basis y axis ", nd.global_transform.basis.y.normalized(), " origin ", nd.global_transform.origin)
		main.get("car").reset()
	if f == 9:
		var nd: Node3D = (main.get("prop_meshes") as Dictionary)[0][0]
		print("after reset: basis y axis ", nd.global_transform.basis.y.normalized(), " knocked ", (main.get("road") as TrackRoad).knocked[0])
		return true
	return false
