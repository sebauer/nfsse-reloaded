extends SceneTree
# CarSound loads the Viper bank (empty string = ok) and a prop hit triggers the one-shot slot 33 on channel 4.
func _initialize() -> void:
	var car := CarModel.new()
	car.start_in_gear = true
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json")))
	var snd := CarSound.new()
	root.add_child(snd)
	snd.car = car
	print("load: '", snd.load_car("DVIPER"), "'")
	car.prop_hit = 5
	snd.last_events.clear()
	snd._on_tick()
	print(snd.last_events)
	quit()
