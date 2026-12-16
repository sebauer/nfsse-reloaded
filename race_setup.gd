## "Configure Race…" popup (game panel button, `--racesetup` opens it at startup): a shortcut to start a test race.
## Mode Time trial (no opponent), Duel (one AI opponent, opponent.gd) or Single race (7 AI opponents: the other 7 cars,
## main.gd set_field, on the game's staggered grid), track and variant, player car, opponent car (Duel)
## and strength (AiDriver.strength), rubber band on / off (AiDriver.rubber), defending on / off (AiTactics.defend; not in the tactics yet). "Start race" applies it through main.gd's own handlers (the panel stays in sync),
## turns the race simulation on and restarts at the start with the countdown; the panel's "Cancel Race" (end_race)
## switches the race simulation off and removes the opponent (free driving). Laps (circuits only: the TR tracks; the race's
## standings, race_order.gd; also --laps=<n>): RaceOrder.LAPS_OPTIONS, default RaceOrder.LAPS_DEFAULT. Positions and the
## results table follow from the race (hud.gd, results.gd). Traffic: cars per km in the player's direction and oncoming
## on the open roads (traffic.gd, main.set_traffic; both 0 = off), for every mode; the "Road traffic" checkbox off gives
## both 0 and keeps the sliders' values for switching it on again. Another track: a slider at the old track's default
## goes to the new one's (main.traffic_own_on).
## Every control has focus_mode NONE like the panel's, so no key stays captured after the popup closes.
class_name RaceSetup
extends PopupPanel

const STRENGTH_DEFAULT := AiDriver.STRENGTH_DEFAULT

var main: Node                     # main.gd
var mode_select: OptionButton      # 0 = Time trial, 1 = Duel, 2 = Single race
var track_select: OptionButton     # main's list: test ground, then main.track_names
var variant_select: OptionButton
var variant_codes: Array[String] = []
var laps_select: OptionButton      # circuits: laps of the race (RaceOrder.LAPS_OPTIONS)
var car_select: OptionButton       # main.car_files
var opp_select: OptionButton       # main.car_files
var strength_slider: HSlider
var strength_label: Label
var rubber_check: CheckBox         # the opponent's rubber band (default on)
var defend_check: CheckBox         # the opponent closes the door against an attack (AiTactics.defend, default on; not used yet)
var traffic_check: CheckBox        # road traffic on / off (off: both densities 0)
var traffic_slider: HSlider        # road traffic, cars per km in the player's direction (main.set_traffic)
var traffic_label: Label
var traffic_track := ""            # the track traffic_slider's value was chosen for (_follow_track)
var traffic_onc_slider: HSlider    # ... oncoming
var traffic_onc_label: Label

func _init(main_: Node) -> void:
	main = main_
	title = "Configure Race"
	popup_window = false; exclusive = true   # modal: stays open until a button (a popup would close on focus loss)
	var th := Theme.new(); th.default_font_size = roundi(16 * main.PANEL_SCALE); theme = th
	var sb := StyleBoxFlat.new(); sb.bg_color = Color(0.08, 0.09, 0.11, 0.94); sb.set_corner_radius_all(4)
	sb.set_content_margin_all(12); add_theme_stylebox_override("panel", sb)
	var box := VBoxContainer.new(); box.custom_minimum_size.x = 380; add_child(box)
	var head := Label.new(); head.text = "Configure Race"; head.add_theme_font_size_override("font_size", 16)
	box.add_child(head)
	mode_select = _option(box, "Mode")
	mode_select.add_item("Time trial (no opponent)"); mode_select.add_item("Duel (one opponent)")
	mode_select.add_item("Single race (7 opponents)")
	mode_select.item_selected.connect(func(_i: int) -> void: _update_enabled())
	track_select = _option(box, "Track")
	track_select.item_selected.connect(_on_track)
	variant_select = _option(box, "Variant")
	laps_select = _option(box, "Laps")
	for n: int in RaceOrder.LAPS_OPTIONS: laps_select.add_item(str(n))
	laps_select.tooltip_text = "Circuits: laps of the race (open roads end at the finish line)"
	car_select = _option(box, "Your car")
	opp_select = _option(box, "Opponent car")
	strength_label = _row_label(box, "")
	strength_slider = HSlider.new(); strength_slider.focus_mode = Control.FOCUS_NONE
	strength_slider.min_value = 0.6; strength_slider.max_value = 1.0; strength_slider.step = 0.01
	strength_slider.value = STRENGTH_DEFAULT
	strength_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	strength_slider.tooltip_text = "Share of the car's calibrated grip and braking limits the AI uses (AiDriver.strength)"
	strength_slider.value_changed.connect(func(v: float) -> void: strength_label.text = "Opponent strength %.2f" % v)
	box.add_child(strength_slider)
	rubber_check = CheckBox.new(); rubber_check.text = "Rubber band"; rubber_check.focus_mode = Control.FOCUS_NONE
	rubber_check.button_pressed = true
	rubber_check.tooltip_text = "The opponents hold back when far ahead and catch up when far behind (AiDriver rubber band, each against you)"
	box.add_child(rubber_check)
	defend_check = CheckBox.new(); defend_check.text = "Opponent defends"; defend_check.focus_mode = Control.FOCUS_NONE
	defend_check.button_pressed = AiTactics.DEFEND_DEFAULT
	defend_check.tooltip_text = "When a car behind attacks (pulls out from behind it, or closes fast before a corner) the opponent closes that door once (AiTactics.defend). Not in the rebuilt tactics yet: no effect for now"
	box.add_child(defend_check)
	traffic_check = CheckBox.new(); traffic_check.text = "Road traffic"; traffic_check.focus_mode = Control.FOCUS_NONE
	traffic_check.button_pressed = true
	traffic_check.tooltip_text = "Road traffic on the open roads (AL, CL, CY); off: none, the densities below are kept"
	traffic_check.toggled.connect(func(_on: bool) -> void: _update_enabled())
	box.add_child(traffic_check)
	for k in 2:
		var l := _row_label(box, "")
		var sl := HSlider.new(); sl.focus_mode = Control.FOCUS_NONE
		sl.min_value = 0.0; sl.max_value = Traffic.DENSITY_MAX; sl.step = 0.5
		sl.value = Traffic.DENSITY_OWN_DEFAULT if k == 0 else Traffic.DENSITY_ONC_DEFAULT
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.tooltip_text = ("Road traffic on the open roads (AL, CL, CY) in your direction: cars per km, 0 = none (default %.1f, on the one-way CY freeways %.1f)" % [Traffic.DENSITY_OWN_DEFAULT, Traffic.DENSITY_OWN_CY]) \
			if k == 0 else ("Oncoming road traffic on the open roads (AL, CL, CY): cars per km, 0 = none (default %.1f)" % Traffic.DENSITY_ONC_DEFAULT)
		var onc := k == 1
		sl.value_changed.connect(func(v: float) -> void: l.text = _traffic_text(v, onc))
		box.add_child(sl)
		if k == 0: traffic_label = l; traffic_slider = sl
		else: traffic_onc_label = l; traffic_onc_slider = sl
	var note := Label.new(); note.add_theme_font_size_override("font_size", 12)
	note.text = "Start race: race simulation on, back to the start with the countdown"
	note.modulate.a = 0.7; box.add_child(note)
	var row := HBoxContainer.new(); row.alignment = BoxContainer.ALIGNMENT_END; box.add_child(row)
	_button(row, "Cancel", hide)
	_button(row, "Start race", func() -> void: hide(); main.run_load(apply.bind(_selection())))   # in steps (loading.gd)

func _on_track(i: int) -> void:
	_fill_variants(i, ""); _follow_track(); _update_enabled()

## The track list's selected track ("" = test ground).
func _track_name() -> String:
	return main.track_names[track_select.selected - 1] if track_select.selected > 0 else ""

## The traffic slider after a change of the selected track (main.traffic_own_on).
func _follow_track() -> void:
	traffic_slider.value = main.traffic_own_on(traffic_slider.value, traffic_track, _track_name())
	traffic_track = _track_name()

## A traffic slider's label (as main.gd's panel).
static func _traffic_text(v: float, oncoming: bool) -> String:
	var w := "oncoming" if oncoming else "your direction"
	return "Traffic, %s: none" % w if v <= 0.0 else "Traffic, %s: %.1f cars per km" % [w, v]

func _row_label(box: VBoxContainer, text: String) -> Label:
	var l := Label.new(); l.text = text; box.add_child(l)
	return l

func _option(box: VBoxContainer, text: String) -> OptionButton:
	var row := HBoxContainer.new(); box.add_child(row)
	var l := Label.new(); l.text = text; l.custom_minimum_size.x = 110; row.add_child(l)
	var ob := OptionButton.new(); ob.focus_mode = Control.FOCUS_NONE; ob.clip_text = true
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(ob)
	return ob

func _button(row: HBoxContainer, text: String, cb: Callable) -> Button:
	var b := Button.new(); b.text = text; b.focus_mode = Control.FOCUS_NONE; b.pressed.connect(cb); row.add_child(b)
	return b

## Opens the popup centred, filled with main's current state.
func open() -> void:
	track_select.clear(); track_select.add_item(main.FLAT_NAME)
	for t in main.track_names: track_select.add_item(t)
	track_select.select(main.track_select.selected)
	_fill_variants(main.track_select.selected, main.variant)
	var li := RaceOrder.LAPS_OPTIONS.find(main.race_laps)
	laps_select.select(li if li >= 0 else RaceOrder.LAPS_OPTIONS.find(RaceOrder.LAPS_DEFAULT))
	car_select.clear(); opp_select.clear()
	for f: String in main.car_files:
		car_select.add_item(f.get_basename()); opp_select.add_item(f.get_basename())
	car_select.select(main.car_select.selected)
	var opp: Opponent = main.opponent
	mode_select.select(0 if opp == null else (2 if main.opponents.size() > 1 else 1))
	var oi: int = main.car_files.find(opp.car_id + ".json") if opp != null else -1
	opp_select.select(oi if oi >= 0 else main.car_select.selected)
	strength_slider.value = opp.strength if opp != null else main.next_strength   # the panel's (default STRENGTH_DEFAULT)
	strength_slider.value_changed.emit(strength_slider.value)
	rubber_check.button_pressed = opp.rubber if opp != null else main.rubber_band
	defend_check.button_pressed = opp.defend if opp != null else main.defend
	traffic_check.button_pressed = main.traffic_own > 0.0 or main.traffic_onc > 0.0
	if traffic_check.button_pressed:
		traffic_slider.value = main.traffic_own; traffic_onc_slider.value = main.traffic_onc
		traffic_track = _track_name()
	elif traffic_slider.value <= 0.0 and traffic_onc_slider.value <= 0.0:   # off: the last on-values stay, else the defaults
		traffic_slider.value = Traffic.own_default(traffic_track); traffic_onc_slider.value = Traffic.DENSITY_ONC_DEFAULT
	_follow_track()
	traffic_slider.value_changed.emit(traffic_slider.value)
	traffic_onc_slider.value_changed.emit(traffic_onc_slider.value)
	_update_enabled()
	size = Vector2i.ZERO; popup_centered()      # the contents' size, centred

func _fill_variants(track_i: int, current: String) -> void:
	variant_codes = [""]
	var t: String = main.track_names[track_i - 1] if track_i > 0 else ""
	for v in ["T", "R"]:
		if t != "" and FileAccess.file_exists("%s/%s/var/%s/map.json" % [main.TRACK_DIR, t, v]): variant_codes.append(v)
	variant_select.clear()
	for v in variant_codes: variant_select.add_item(main.VARIANT_NAMES[v])
	variant_select.select(maxi(variant_codes.find(current), 0))
	variant_select.disabled = variant_codes.size() < 2

func _update_enabled() -> void:
	var duel := mode_select.selected == 1
	var ai := mode_select.selected != 0                      # Duel or Single race: strength, rubber band, defend
	opp_select.disabled = not duel; strength_slider.editable = ai; rubber_check.disabled = not ai
	defend_check.disabled = not ai
	laps_select.disabled = not is_circuit(track_select.selected)
	strength_label.modulate.a = 1.0 if ai else 0.5
	var tr := traffic_check.button_pressed
	traffic_slider.editable = tr; traffic_onc_slider.editable = tr
	traffic_label.modulate.a = 1.0 if tr else 0.5; traffic_onc_label.modulate.a = traffic_label.modulate.a

func _selection() -> Dictionary:
	var oi := opp_select.selected
	return {"track": track_select.selected, "variant": variant_codes[maxi(variant_select.selected, 0)],
		"car": car_select.selected, "opponent": main.car_files[oi].get_basename() if mode_select.selected == 1 and oi >= 0 else "",
		"field": mode_select.selected == 2, "laps": RaceOrder.LAPS_OPTIONS[maxi(laps_select.selected, 0)],
		"strength": strength_slider.value, "rubber": rubber_check.button_pressed, "defend": defend_check.button_pressed,
		"traffic_own": traffic_slider.value if traffic_check.button_pressed else 0.0,
		"traffic_oncoming": traffic_onc_slider.value if traffic_check.button_pressed else 0.0}

## Starts a race: `sel` = {track: index into main's track list (0 = test ground), variant: "" | "T" | "R", car: index
## into main.car_files, opponent: car id ("" = time trial), field: a single race (true: the 7 cars other than the
## player's, main.field_cars; `opponent` ignored), strength: AiDriver.strength (every opponent), rubber: rubber band on
## (default true), defend: the opponents defend (default AiTactics.DEFEND_DEFAULT), laps: circuits' laps (default:
## main's current), traffic_own / traffic_oncoming: cars per km in the player's direction / oncoming, traffic: both
## (default: main's current)}. Through main's handlers. "Start race" runs it as a load in steps (main.run_load, loading.gd: the
## overlay draws between the track, the player's car and every opponent's parts); called directly (the checks,
## headless) it runs in one go.
func apply(sel: Dictionary) -> void:
	var opp: Opponent = main.opponent
	var field: bool = sel.get("field", false)
	if opp != null and (field != (main.opponents.size() > 1) or (not field and opp.car_id != sel.get("opponent", ""))):
		main.set_opponent("", 0.0)                            # not reloaded with the track
	var ti: int = sel.get("track", main.track_select.selected)
	var v: String = sel.get("variant", main.variant)
	var new_track: bool = ti != main.track_select.selected or v != main.variant
	var ci: int = sel.get("car", main.car_select.selected)
	var new_car: bool = ci >= 0 and ci != main.car_select.selected
	var strength: float = sel.get("strength", STRENGTH_DEFAULT)
	var rubber: bool = sel.get("rubber", true)
	# the overlay's plan (a stepped load only): the opponents' cars, their models unless they are kept
	var ids: Array = main.field_cars(main.car_files[ci].get_basename() if new_car else "") if field else (
		[sel.opponent] if str(sel.get("opponent", "")) != "" else [])
	var kept: Array = []
	for o: Opponent in main.opponents: kept.append(o.car_id)
	main.load_plan(new_track, new_car, ids, strength, rubber, kept != ids, ti == 0)
	if new_track:
		main.variant = v
		main.track_select.select(ti); await main.track_load(ti)   # also hands the new road to an existing opponent
	if new_car:
		await main.loading.step("Your car %s…" % RaceOrder.car_title(main.car_files[ci].get_basename()), main.LOAD_CAR)
		main.car_select.select(ci); main._on_car_selected(ci)
	if field:
		await main.set_field(main.field_cars(), strength, rubber, sel.get("defend", AiTactics.DEFEND_DEFAULT))
	else:
		await main.set_opponent(sel.get("opponent", ""), strength, rubber, sel.get("defend", AiTactics.DEFEND_DEFAULT))
	if sel.has("laps"): main.set_laps(int(sel.laps))
	if sel.has("traffic"): main.set_traffic(float(sel.traffic), float(sel.traffic))
	if sel.has("traffic_own") or sel.has("traffic_oncoming"):
		main.set_traffic(float(sel.get("traffic_own", main.traffic_own)), float(sel.get("traffic_oncoming", main.traffic_onc)))
	main.set_race(true)                                       # race simulation on: back to the start, countdown

## Track list index `i` (0 = test ground) is a circuit (the TR tracks; the road data's closed flag).
func is_circuit(i: int) -> bool:
	return i > 0 and i - 1 < main.track_names.size() and str(main.track_names[i - 1]).begins_with("TR")

## Back to free driving: race simulation off, no opponents.
func end_race() -> void:
	main.set_opponent("", 0.0)
	main.set_race(false)
