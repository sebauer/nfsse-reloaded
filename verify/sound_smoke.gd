extends SceneTree
# CarSound loads the Viper banks (empty string = ok) and a prop hit starts the one-shot slot 33 on the pool.
func _initialize() -> void:
	var car := CarModel.new()
	car.start_in_gear = true
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("DVIPER"))))
	var snd := CarSound.new()
	root.add_child(snd)
	snd.car = car
	print("load: '", snd.load_car("DVIPER"), "'")
	car.prop_hit = 5
	snd.tick()
	print(snd.last_shots, " ", snd.state().keys())
	quit()
