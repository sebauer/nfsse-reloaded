extends SceneTree
# The game panel (F1, main.gd _build_ui): every setting still there, each in a tab and a group.
#   Godot --headless --path . -s res://verify/panel_rows.gd [-- --list]
# Builds the panel as the game does and walks it in order: every interactive control (slider, check box, option
# button, button) is a row, named by its own text or the label beside / above it, with its tab and group path and its
# state (a slider's min, max, step and value; a check box's state; an option button's items and selection), so a
# before / after diff of the --list output shows moved, renamed or lost rows and changed defaults.
# PASS: at least EXPECTED_ROWS rows (raise it when rows are added on purpose: a lower count = a row lost), every row
# except the car / track / race controls at the top inside a tab page and a group (FoldableContainer), and every tab
# page has rows.
const EXPECTED_ROWS := 134
var main: Node
var f := 0

func _initialize() -> void:
	var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
	main = sc.instantiate()
	root.add_child(main)

func _process(_d: float) -> bool:
	f += 1
	if f < 10: return false
	var panel: Control = main.get("ui_panel")
	var rows: Array[String] = []
	var orphans: Array[String] = []
	var stack: Array = [[panel, []]]
	var tabs := {}
	while not stack.is_empty():
		var it: Array = stack.pop_back()
		var n: Node = it[0]; var path: Array = it[1]
		var p := path.duplicate()
		if n is FoldableContainer: p.append((n as FoldableContainer).title)
		elif n.has_meta("panel_tab"):
			p.append("[%s]" % n.get_meta("panel_tab")); tabs[str(n.get_meta("panel_tab"))] = 0
		var kids := n.get_children()
		kids.reverse()
		for c in kids: stack.append([c, p])
		var row := _row(n)
		if row == "": continue
		var line := "%s | %s" % [" > ".join(p), row]
		rows.append(line)
		if p.size() < 2 and not _top(n): orphans.append(line)
		for t: String in p:
			if t.begins_with("["): tabs[t.substr(1, t.length() - 2)] += 1
	if "--list" in OS.get_cmdline_user_args():
		for r in rows: print("ROW ", r)
	for t: String in tabs:
		if tabs[t] == 0: orphans.append("tab [%s] has no rows" % t)
	var ok := rows.size() >= EXPECTED_ROWS and orphans.is_empty()
	for o in orphans: print("  outside a tab / group: ", o)
	print("panel rows: %d (expected at least %d), tabs %d %s" % [rows.size(), EXPECTED_ROWS, tabs.size(), tabs.keys()])
	print("PASS" if ok else "FAIL")
	quit(0 if ok else 1)
	return true

## The car / track / race controls at the panel's top (above the tabs).
func _top(n: Node) -> bool:
	return n == main.get("car_select") or n == main.get("track_select") or n == main.get("variant_select") \
		or (n is Button and (n as Button).text in ["Configure Race…", "Cancel Race"])

## "type | name | state" of an interactive control, "" for anything else.
func _row(n: Node) -> String:
	if n is HSlider:
		var s := n as HSlider
		return "slider | %s | %s .. %s step %s = %s" % [_name(s), s.min_value, s.max_value, s.step, s.value]
	if n is CheckBox:
		var c := n as CheckBox
		return "check | %s | %s" % [_clean(c.text), "on" if c.button_pressed else "off"]
	if n is OptionButton:
		var o := n as OptionButton
		if n == main.get("car_select") or n == main.get("track_select") or n == main.get("variant_select"):
			return "option | %s | (content per install)" % ["car", "track", "variant"][[main.get("car_select"), main.get("track_select"), main.get("variant_select")].find(n)]
		var items: Array[String] = []
		for i in o.item_count: items.append(o.get_item_text(i))
		return "option | %s | %s = %d" % [_name(o), " / ".join(items), o.selected]
	if n is Button and not n is FoldableContainer:
		var b := n as Button
		if b.has_meta("panel_tab_button"): return ""
		return "button | %s |" % _clean(b.text)
	return ""

## The label beside the control (same row, before it) or above it (the previous sibling); a slider under a check box
## takes the check box's text.
func _name(c: Control) -> String:
	var par := c.get_parent()
	var i := c.get_index()
	if par is HBoxContainer:
		for k in range(i - 1, -1, -1):
			var s := par.get_child(k)
			if s is Label: return _clean((s as Label).text)
	if i > 0:
		var s := par.get_child(i - 1)
		if s is Label: return _clean((s as Label).text)
		if s is CheckBox: return _clean((s as CheckBox).text) + " (slider)"
	return "(unnamed: %s)" % c.tooltip_text.get_slice("\n", 0).left(60)

## Text without the live numbers (labels show values).
func _clean(t: String) -> String:
	var re := RegEx.create_from_string("[-+−]?\\d+([.,]\\d+)?")
	return re.sub(t.get_slice("\n", 0), "#", true).strip_edges()
