extends SceneTree
# main.gd's "Configure Race…" popup (race_setup.gd): opens it, then its apply path: Duel creates the opponent with the
# chosen car and strength and turns the race simulation on (rubber band on by default: checkbox checked, driver on
# with the player as reference); a second Duel with another strength keeps the car; the "Rubber band" checkbox off
# (selection rubber = false) keeps the car and switches the driver's rubber band off, the popup shows it unchecked;
# Single race creates 7 opponents (the 7 cars other than the player's, one strength) and the popup shows it, a Duel
# after it leaves one opponent; Laps 5 reach main and the race's standings (race_order.gd) and the popup shows them; Time
# trial removes the opponent; end_race (the panel's "Cancel Race") switches the race simulation off.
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
	ok = ok and rs.rubber_check.button_pressed and rs.rubber_check.disabled
	var rb := func(o: Opponent) -> bool: return o.rubber and (o.ai.rubber if main.get("road") != null else true)
	rs.apply({"track": main.get("track_select").selected, "variant": "", "car": files.find("DVIPER.json"),
		"opponent": "CZR1", "strength": 0.7})
	var o: Opponent = main.get("opponent")
	var duel: bool = o != null and o.car_id == "CZR1" and is_equal_approx(eff.call(o), 0.7) and main.get("race_on")
	print("duel: opponent %s strength %.2f race %s" % [o.car_id if o else "-", eff.call(o) if o else 0.0, main.get("race_on")])
	rs.apply({"opponent": "CZR1", "strength": 0.9})
	var o2: Opponent = main.get("opponent")
	var kept: bool = o2 == o and is_equal_approx(eff.call(o2), 0.9) and rb.call(o2)
	print("same car, strength 0.9: kept %s strength %.2f rubber band %s" % [o2 == o, eff.call(o2) if o2 else 0.0, rb.call(o2) if o2 else false])
	rs.open()
	ok = ok and rs.mode_select.selected == 1 and rs.opp_select.get_item_text(rs.opp_select.selected) == "CZR1"
	ok = ok and rs.rubber_check.button_pressed and not rs.rubber_check.disabled
	rs.hide()
	rs.apply({"opponent": "CZR1", "strength": 0.9, "rubber": false})
	var o3: Opponent = main.get("opponent")
	var off: bool = o3 == o and not o3.rubber and not o3.ai.rubber and o3.car.power_scale == 1.0
	rs.open()
	off = off and not rs.rubber_check.button_pressed
	rs.hide()
	print("rubber band off: kept %s opponent %s driver %s, checkbox %s" % [o3 == o, o3.rubber, o3.ai.rubber, rs.rubber_check.button_pressed])
	ok = ok and off
	rs.apply({"field": true, "strength": 0.8})
	var ops: Array = main.get("opponents")
	var ids := []
	for op: Opponent in ops: ids.append(op.car_id)
	var single: bool = ops.size() == 7 and not "DVIPER" in ids and main.get("race_on")
	for op: Opponent in ops: single = single and is_equal_approx(eff.call(op), 0.8)
	rs.open()
	single = single and rs.mode_select.selected == 2 and rs.opp_select.disabled and rs.strength_slider.editable
	rs.hide()
	print("single race: %d opponents %s race %s" % [ops.size(), ",".join(ids), main.get("race_on")])
	rs.apply({"opponent": "CZR1", "strength": 0.9})
	var back: bool = (main.get("opponents") as Array).size() == 1 and (main.get("opponent") as Opponent).car_id == "CZR1"
	print("duel after the single race: %d opponent(s)" % (main.get("opponents") as Array).size())
	ok = ok and single and back
	# laps (circuits; the standings take them in a race): 5, shown by the popup
	rs.apply({"opponent": "CZR1", "strength": 0.9, "laps": 5})
	var rc: RaceOrder = main.get("race")
	rs.open()
	var laps_ok: bool = main.get("race_laps") == 5 and rc.laps == 5 and rs.laps_select.get_item_text(rs.laps_select.selected) == "5"
	rs.hide()
	print("laps 5: race_laps %d, standings %d, popup %s (disabled %s on a non-circuit)" % [main.get("race_laps"), rc.laps,
		rs.laps_select.get_item_text(rs.laps_select.selected), rs.laps_select.disabled])
	ok = ok and laps_ok
	rs.apply({"opponent": ""})
	var tt: bool = main.get("opponent") == null and main.get("race_on")
	print("time trial: opponent %s race %s" % [main.get("opponent"), main.get("race_on")])
	rs.end_race()
	var ended: bool = not main.get("race_on") and main.get("cancel_race_btn").disabled
	ok = ok and duel and kept and tt and ended
	print("race_setup: %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
	return true
