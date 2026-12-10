## "Configure Race…" popup (game panel button, `--racesetup` opens it at startup): a shortcut to start a test race.
## Mode Time trial (no opponent) or Duel (one AI opponent, opponent.gd), track and variant, player car, opponent car
## and strength (AiDriver.strength), rubber band on / off (AiDriver.rubber), defending on / off (AiRacecraft.defend). "Start race" applies it through main.gd's own handlers (the panel stays in sync),
## turns the race simulation on and restarts at the start with the countdown; the panel's "Cancel Race" (end_race)
## switches the race simulation off and removes the opponent (free driving). Nothing else: no results, laps or positions.
## Every control has focus_mode NONE like the panel's, so no key stays captured after the popup closes.
class_name RaceSetup
extends PopupPanel

const STRENGTH_DEFAULT := AiDriver.STRENGTH_DEFAULT

var main: Node                     # main.gd
var mode_select: OptionButton      # 0 = Time trial, 1 = Duel
var track_select: OptionButton     # main's list: test ground, then main.track_names
var variant_select: OptionButton
var variant_codes: Array[String] = []
var car_select: OptionButton       # main.car_files
var opp_select: OptionButton       # main.car_files
var strength_slider: HSlider
var strength_label: Label
var rubber_check: CheckBox         # the opponent's rubber band (default on)
var tactics_check: CheckBox        # the rebuilt tactics (ai_tactics.gd) instead of the old racecraft (AiDriver.rc_new, --rc=new|old)
var defend_check: CheckBox         # the opponent closes the door against an attack (AiRacecraft.defend, default on)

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
	mode_select.item_selected.connect(func(_i: int) -> void: _update_enabled())
	track_select = _option(box, "Track")
	track_select.item_selected.connect(func(i: int) -> void: _fill_variants(i, ""))
	variant_select = _option(box, "Variant")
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
	rubber_check.tooltip_text = "The opponent holds back when far ahead and catches up when far behind (AiDriver rubber band)"
	box.add_child(rubber_check)
	defend_check = CheckBox.new(); defend_check.text = "Opponent defends"; defend_check.focus_mode = Control.FOCUS_NONE
	defend_check.button_pressed = AiRacecraft.DEFEND_DEFAULT
	defend_check.tooltip_text = "When a car behind attacks (pulls out from behind it, or closes fast before a corner) the opponent closes that door once (AiRacecraft.defend)"
	box.add_child(defend_check)
	tactics_check = CheckBox.new(); tactics_check.text = "New AI tactics (rebuild)"; tactics_check.focus_mode = Control.FOCUS_NONE
	tactics_check.button_pressed = AiDriver.rc_new
	tactics_check.tooltip_text = "On: the rebuilt tactics (ai_tactics.gd: follow, right of way, passing; no defending yet). Off: the old racecraft (ai_racecraft.gd). Command line: --rc=new|old"
	box.add_child(tactics_check)
	var note := Label.new(); note.add_theme_font_size_override("font_size", 12)
	note.text = "Start race: race simulation on, back to the start with the countdown"
	note.modulate.a = 0.7; box.add_child(note)
	var row := HBoxContainer.new(); row.alignment = BoxContainer.ALIGNMENT_END; box.add_child(row)
	_button(row, "Cancel", hide)
	_button(row, "Start race", func() -> void: apply(_selection()); hide())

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
	car_select.clear(); opp_select.clear()
	for f: String in main.car_files:
		car_select.add_item(f.get_basename()); opp_select.add_item(f.get_basename())
	car_select.select(main.car_select.selected)
	var opp: Opponent = main.opponent
	mode_select.select(1 if opp != null else 0)
	var oi: int = main.car_files.find(opp.car_id + ".json") if opp != null else -1
	opp_select.select(oi if oi >= 0 else main.car_select.selected)
	strength_slider.value = opp.strength if opp != null else main.next_strength   # the panel's (default STRENGTH_DEFAULT)
	strength_slider.value_changed.emit(strength_slider.value)
	rubber_check.button_pressed = opp.rubber if opp != null else main.rubber_band
	defend_check.button_pressed = opp.defend if opp != null else main.defend
	tactics_check.button_pressed = AiDriver.rc_new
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
	opp_select.disabled = not duel; strength_slider.editable = duel; rubber_check.disabled = not duel
	defend_check.disabled = not duel; tactics_check.disabled = not duel
	strength_label.modulate.a = 1.0 if duel else 0.5

func _selection() -> Dictionary:
	var oi := opp_select.selected
	return {"track": track_select.selected, "variant": variant_codes[maxi(variant_select.selected, 0)],
		"car": car_select.selected, "opponent": main.car_files[oi].get_basename() if mode_select.selected == 1 and oi >= 0 else "",
		"strength": strength_slider.value, "rubber": rubber_check.button_pressed, "defend": defend_check.button_pressed,
		"rc_new": tactics_check.button_pressed}

## Starts a race: `sel` = {track: index into main's track list (0 = test ground), variant: "" | "T" | "R", car: index
## into main.car_files, opponent: car id ("" = time trial), strength: AiDriver.strength, rubber: rubber band on (default
## true), defend: the opponent defends (default AiRacecraft.DEFEND_DEFAULT)}. Through main's handlers.
func apply(sel: Dictionary) -> void:
	var opp: Opponent = main.opponent
	if opp != null and opp.car_id != sel.get("opponent", ""): main.set_opponent("", 0.0)   # not reloaded with the track
	var ti: int = sel.get("track", main.track_select.selected)
	var v: String = sel.get("variant", main.variant)
	if ti != main.track_select.selected or v != main.variant:
		main.variant = v
		main.track_select.select(ti); main._on_track_selected(ti)    # also hands the new road to an existing opponent
	var ci: int = sel.get("car", main.car_select.selected)
	if ci >= 0 and ci != main.car_select.selected:
		main.car_select.select(ci); main._on_car_selected(ci)
	main.set_opponent(sel.get("opponent", ""), sel.get("strength", STRENGTH_DEFAULT), sel.get("rubber", true),
		sel.get("defend", AiRacecraft.DEFEND_DEFAULT))
	AiDriver.rc_new = sel.get("rc_new", AiDriver.rc_new)      # new opponents; the existing one switched here
	if main.opponent != null: main.opponent.ai.set_rc(AiDriver.rc_new)
	main.set_race(true)                                       # race simulation on: back to the start, countdown

## Back to free driving: race simulation off, no opponent.
func end_race() -> void:
	main.set_opponent("", 0.0)
	main.set_race(false)
