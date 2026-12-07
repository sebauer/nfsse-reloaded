extends SceneTree
# main.gd's "Configure Race…" popup (race_setup.gd): opens it, then its apply path: Duel creates the opponent with the
# chosen car and strength and turns the race simulation on; a second Duel with another strength keeps the car;
# Time trial removes the opponent; end_race (the panel's "Cancel Race") switches the race simulation off.
#   Godot --headless --path . -s res://verify/race_setup.gd -- --track=AL1
var main: Node
var f := 0
func _initialize() -> void:
	var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
	main = sc.instantiate()
	root.add_child(main)
func _process(_d: float) -> bool:
	f += 1
	if f < 3: return false
	var rs: RaceSetup = main.get("race_setup")
	var files: Array = main.get("car_files")
	var ok := true
	var eff := func(o: Opponent) -> float: return o.ai.strength if main.get("road") != null else o.strength   # test ground: no AI setup
	rs.open()
	ok = ok and rs.visible and rs.mode_select.selected == 0 and rs.opp_select.disabled
	rs.apply({"track": main.get("track_select").selected, "variant": "", "car": files.find("DVIPER.json"),
		"opponent": "CZR1", "strength": 0.7})
	var o: Opponent = main.get("opponent")
	var duel: bool = o != null and o.car_id == "CZR1" and is_equal_approx(eff.call(o), 0.7) and main.get("race_on")
	print("duel: opponent %s strength %.2f race %s" % [o.car_id if o else "-", eff.call(o) if o else 0.0, main.get("race_on")])
	rs.apply({"opponent": "CZR1", "strength": 0.9})
	var o2: Opponent = main.get("opponent")
	var kept := o2 == o and is_equal_approx(eff.call(o2), 0.9)
	print("same car, strength 0.9: kept %s strength %.2f" % [o2 == o, eff.call(o2) if o2 else 0.0])
	rs.open()
	ok = ok and rs.mode_select.selected == 1 and rs.opp_select.get_item_text(rs.opp_select.selected) == "CZR1"
	rs.hide()
	rs.apply({"opponent": ""})
	var tt: bool = main.get("opponent") == null and main.get("race_on")
	print("time trial: opponent %s race %s" % [main.get("opponent"), main.get("race_on")])
	rs.end_race()
	var ended: bool = not main.get("race_on") and main.get("cancel_race_btn").disabled
	ok = ok and duel and kept and tt and ended
	print("race_setup: %s" % ("PASS" if ok else "FAIL"))
	return true
