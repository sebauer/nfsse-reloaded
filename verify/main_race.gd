extends SceneTree
# main.gd with the race simulation switched on through its checkbox: the countdown starts at the reset, the HUD
# shows the start lights, the start camera runs and ends, the car stands until the green light, the HUD clock
# follows the race clock; switched off again: no countdown. Run with and without a track:
#   Godot --headless --path . -s res://verify/main_race.gd -- --track=AL1
var main: Node
var f := 0
var p0 := Vector2.ZERO
var log := []
func _initialize() -> void:
	var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
	main = sc.instantiate()
	root.add_child(main)
func _process(_d: float) -> bool:
	f += 1
	var rs: RaceStart = main.get("race_start")
	var car: CarModel = main.get("car")
	var hud: GameHud = main.get("game_hud")
	if f == 3:
		(main.get("race_check") as CheckBox).button_pressed = true      # _set_race_sim(true): reset + countdown
		p0 = car.pos
		print("race on: clock %d, counting %s, lights %s, start camera %s, track %s" % [
			rs.clock, rs.counting(), rs.lights_shown(), rs.intro, car.track != null])
	if f > 3 and f % 60 == 0:
		log.append("frame %d clock %d lamps %s %s %s %s %s intro %s hud clock %.2f moved %.3f" % [f, rs.clock,
			rs.lamp(0), rs.lamp(1), rs.lamp(2), rs.lamp(3), rs.lamp(4), rs.intro, hud.clock, (car.pos - p0).length()])
	if f == 400:
		for l in log: print(l)
		var ok := rs.clock > 360 and not rs.intro and not rs.lights_shown() and (car.pos - p0).length() < 0.05 \
				and absf(hud.clock - rs.race_time()) < 1e-6
		(main.get("race_check") as CheckBox).button_pressed = false
		ok = ok and not rs.counting() and not rs.intro and not rs.lights_shown()
		print("main_race: %s (clock %d, race time %.2f s, car moved %.3f m)" % ["PASS" if ok else "FAIL", rs.clock,
			rs.race_time(), (car.pos - p0).length()])
		return true
	return false
