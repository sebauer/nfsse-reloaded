## The engine sound lab: a window in the game with every number of the simulated engine (F6, or the button in the panel's
## Sound tab). TUNING AID of the branch engine-sound; the state behind it is EngineLab, the rows are EngineParams.GROUPS.
## A panel of its own rather than a Window: no control here takes the keyboard (focus none, but the preset's name while it
## is typed), so the car goes on being driven. Move: title bar. Size: the corner at the bottom right.
class_name EngineLabWindow
extends PanelContainer

const FONT := 13
const GOLD := Color(1, 0.85, 0.3)
const CHANGED := Color(0.45, 0.9, 1.0)
const DIM := Color(0.72, 0.72, 0.72)
const MIN_SIZE := Vector2(560, 260)
const STEPS := 400.0                 # a slider's steps from end to end

var variant_select: OptionButton     # the panel's, kept in step

class Row:
	var name := ""; var def: Array = []; var box: Control
	var label: Label; var slider: HSlider; var number: Label; var reset: Button
	var flags := {}                  # sources: "mute" / "solo" / "Out" / "Cab" -> Button
	var direct := false              # the slider holds the value itself, else a position 0 ... 1
	var log_scale := false; var tip := ""; var tip_end := ""

var rows: Array[Row] = []
var folds: Array[FoldableContainer] = []
var start: OptionButton
var ab: Button
var undo_btn: Button
var presets: OptionButton
var preset_name: LineEdit
var status: Label
var only_changed: CheckBox
var _drag := 0                       # 1 = moving, 2 = sizing
var _seen := -1                      # EngineLab.rev shown
var _mix_seen := {}
var _built := false
var _message_until := 0

func _init() -> void:
	visible = false; mouse_filter = Control.MOUSE_FILTER_STOP

func toggle() -> void:
	if not _built: _build()
	visible = not visible
	_keep_window()

## Place, size and what is unfolded, for the next start.
func _keep_window() -> void:
	var u := []
	for k in folds.size():
		if not folds[k].folded: u.append(EngineParams.GROUPS[k][0])
	EngineLab.window = {"open": visible, "x": position.x, "y": position.y, "w": size.x, "h": size.y, "unfolded": u}; EngineLab._dirty_at = Time.get_ticks_msec()

func _exit_tree() -> void:
	if EngineLab._dirty_at > 0: EngineLab.save()
	EngineLab.sliders.clear()

func _ready() -> void:
	if EngineLab.window.get("open", false): toggle.call_deferred()

func _build() -> void:
	_built = true; EngineLab.ready()
	var th := Theme.new(); th.default_font_size = FONT; theme = th
	for cls: String in ["Button", "OptionButton"]:
		for st: Array in [["normal", 0.12], ["hover", 0.22], ["pressed", 0.3], ["hover_pressed", 0.36], ["disabled", 0.05]]:
			var sb := StyleBoxFlat.new(); sb.bg_color = Color(1, 1, 1, st[1]); sb.set_corner_radius_all(3); sb.content_margin_left = 6; sb.content_margin_right = 6; sb.content_margin_top = 1; sb.content_margin_bottom = 1
			th.set_stylebox(st[0], cls, sb)
	var bg := StyleBoxFlat.new(); bg.bg_color = Color(0.09, 0.1, 0.12, 0.93); bg.set_corner_radius_all(5); bg.set_content_margin_all(8)
	bg.border_color = Color(1, 1, 1, 0.25); bg.set_border_width_all(1)
	add_theme_stylebox_override("panel", bg)
	var all := VBoxContainer.new(); add_child(all)
	# title
	var bar := HBoxContainer.new(); all.add_child(bar); bar.mouse_filter = Control.MOUSE_FILTER_STOP
	bar.mouse_default_cursor_shape = Control.CURSOR_MOVE; bar.gui_input.connect(_dragged.bind(1))
	var title := Label.new(); title.text = "Engine Sound Lab"; title.add_theme_font_size_override("font_size", 16); title.add_theme_color_override("font_color", GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL; title.mouse_filter = Control.MOUSE_FILTER_IGNORE; bar.add_child(title)
	_button(bar, "Close (F6)", "Settings stay. They are kept for the next start of the game too", toggle)
	# tools
	var t1 := HFlowContainer.new(); all.add_child(t1)
	start = OptionButton.new(); start.focus_mode = Control.FOCUS_NONE
	for t in EngineSim.VARIANTS: start.add_item(t)
	start.tooltip_text = "Starting point: loads that engine as it is, your changes to the engine go (Undo brings them back).\nThe mix and the driving tryout stay. The same as Engine variant in the panel"
	start.item_selected.connect(func(i: int) -> void: EngineLab.set_variant(i + 1))
	_label(t1, "Start from"); t1.add_child(start)
	undo_btn = _button(t1, "Undo", "Takes back the last change (up to %d)" % EngineLab.UNDO_MAX, func() -> void: _say("Undone" if EngineLab.undo() else "Nothing to undo"))
	_button(t1, "Reset all", "Everything back to the starting point as it is, the mix and the driving too. Undo brings it back", func() -> void: EngineLab.reset_all(); _say("All back to the default"))
	_button(t1, "Store for A / B", "Keeps the present setting as the other one", func() -> void: EngineLab.store(); _say("Stored. Change something, then A / B switches between the two"))
	ab = _button(t1, "A / B", "Changes between the present setting and the stored one, each as loud as it is", func() -> void:
		if EngineLab.stored.is_empty(): _say("Nothing stored yet: Store for A / B first"); return
		EngineLab.swap())
	var t2 := HFlowContainer.new(); all.add_child(t2)
	_button(t2, "Copy settings", "What differs from the starting point as one line: on the clipboard and in the log, to paste into the chat", func() -> void:
		var t := EngineLab.to_text(); DisplayServer.clipboard_set(t); print(t); _say("Copied: " + t))
	_button(t2, "Paste settings", "Reads such a line from the clipboard", func() -> void:
		var d := EngineLab.from_text(DisplayServer.clipboard_get())
		if d.is_empty(): _say("No settings on the clipboard"); return
		EngineLab.remember(); var unknown := EngineLab.set_state(d)
		_say("Pasted" if unknown.is_empty() else "Pasted, but unknown: " + ", ".join(unknown)))
	_label(t2, "   Presets"); presets = OptionButton.new(); presets.focus_mode = Control.FOCUS_NONE; presets.custom_minimum_size.x = 130; t2.add_child(presets)
	presets.item_selected.connect(func(i: int) -> void: preset_name.text = presets.get_item_text(i))
	_button(t2, "Load", "Loads the chosen preset", func() -> void:
		var n := presets.get_item_text(presets.selected) if presets.selected >= 0 else ""
		if EngineLab.presets.has(n): EngineLab.remember(); EngineLab.set_state(EngineLab.presets[n]); _say("Loaded: " + n))
	preset_name = LineEdit.new(); preset_name.custom_minimum_size.x = 130; preset_name.placeholder_text = "name"; preset_name.focus_mode = Control.FOCUS_CLICK
	preset_name.tooltip_text = "Name to save under. The keys still drive the car while you type: better standing still. Enter ends it"
	preset_name.text_submitted.connect(func(_t: String) -> void: preset_name.release_focus()); t2.add_child(preset_name)
	_button(t2, "Save", "Saves the present setting under that name", func() -> void:
		var n := preset_name.text.strip_edges(); if n == "": n = "preset %d" % (EngineLab.presets.size() + 1)
		preset_name.release_focus(); EngineLab.presets[n] = EngineLab.state(); EngineLab.save(); _fill_presets(n); _say("Saved: " + n))
	_button(t2, "Delete", "Deletes the chosen preset", func() -> void:
		if presets.selected >= 0: EngineLab.presets.erase(presets.get_item_text(presets.selected)); EngineLab.save(); _fill_presets(""))
	var t3 := HBoxContainer.new(); all.add_child(t3)
	only_changed = CheckBox.new(); only_changed.text = "Only what is changed"; only_changed.focus_mode = Control.FOCUS_NONE; t3.add_child(only_changed)
	only_changed.toggled.connect(func(_on: bool) -> void: _seen = -1)
	var hint := _label(t3, "Point at a name to read what you hear.   * = builds the engine anew (0.3 s)   Double click = default"); hint.add_theme_color_override("font_color", DIM)
	status = Label.new(); status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS; status.clip_text = true; status.add_theme_color_override("font_color", CHANGED); all.add_child(status)
	# rows
	var scroll := ScrollContainer.new(); scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL; scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED; all.add_child(scroll)
	var list := VBoxContainer.new(); list.size_flags_horizontal = Control.SIZE_EXPAND_FILL; scroll.add_child(list)
	for g: Array in EngineParams.GROUPS:
		var fc := FoldableContainer.new(); fc.title = g[0]; fc.focus_mode = Control.FOCUS_NONE; fc.folded = not g[0] in EngineLab.window.get("unfolded", ["Sources"]); list.add_child(fc); folds.append(fc)
		fc.folding_changed.connect(func(_f: bool) -> void: _keep_window())
		var box := VBoxContainer.new(); box.add_theme_constant_override("separation", 1); fc.add_child(box)
		if g[1] != "":
			var l := _label(box, g[1]); l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; l.add_theme_color_override("font_color", DIM)
		for d: Array in g[2]: _row(box, d)
	# the corner to size it
	var corner := Label.new(); corner.text = "///"; corner.size_flags_horizontal = Control.SIZE_SHRINK_END; corner.mouse_filter = Control.MOUSE_FILTER_STOP; corner.add_theme_color_override("font_color", DIM)
	corner.mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE; corner.tooltip_text = "Drag to size the window"; corner.gui_input.connect(_dragged.bind(2)); all.add_child(corner)
	_fill_presets("")
	custom_minimum_size = MIN_SIZE
	var screen := get_viewport_rect().size; var w := EngineLab.window
	size = Vector2(w.get("w", 640.0), w.get("h", minf(620.0, screen.y - 120.0))); position = Vector2(w.get("x", 16.0), w.get("y", 60.0)); _keep_inside()
	if EngineLab.message != "": _say(EngineLab.message, 15000); EngineLab.message = ""

func _label(to: Control, t: String) -> Label:
	var l := Label.new(); l.text = t; to.add_child(l); return l

func _button(to: Control, t: String, tip: String, act: Callable, toggle_on := false) -> Button:
	var b := Button.new(); b.text = t; b.tooltip_text = tip; b.focus_mode = Control.FOCUS_NONE; to.add_child(b)
	if toggle_on: b.toggle_mode = true
	else: b.pressed.connect(act)
	return b

func _row(to: Control, d: Array) -> void:
	var r := Row.new(); r.name = d[0]; r.def = d; r.log_scale = d[5]; var is_source: bool = r.name in EngineParams.SOURCES
	var box := HBoxContainer.new(); to.add_child(box); r.box = box
	var rebuilds := EngineLab.rebuilds(r.name)
	var lo := EngineLab.lo(r.name); var hi := EngineLab.hi(r.name)
	r.label = _label(box, String(d[1]) + (" *" if rebuilds else "")); r.label.custom_minimum_size.x = 190 if is_source else 270
	r.label.clip_text = true; r.label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS; r.label.mouse_filter = Control.MOUSE_FILTER_STOP
	r.label.gui_input.connect(func(e: InputEvent) -> void: if _double(e): _reset_row(r))
	if is_source:
		for f: Array in [["mute", "M", "Mute"], ["solo", "S", "Solo: only the soloed sources are heard"]]:
			var b := _button(box, f[1], f[2], Callable(), true); r.flags[f[0]] = b
			b.toggled.connect(func(on: bool) -> void: EngineLab.remember(); EngineLab.set_flag(r.name, f[0], on))
	r.slider = HSlider.new(); r.slider.focus_mode = Control.FOCUS_NONE; r.slider.scrollable = false
	r.slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL; r.slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER; r.slider.custom_minimum_size.x = 120
	r.direct = EngineLab.MIX.has(r.name) or r.name == "crossAfter"
	if EngineLab.MIX.has(r.name): r.slider.min_value = lo; r.slider.max_value = hi; r.slider.step = EngineLab.MIX[r.name][3]
	elif r.name == "crossAfter": r.slider.min_value = lo; r.slider.max_value = hi; r.slider.step = 1
	else: r.slider.min_value = 0; r.slider.max_value = 1; r.slider.step = 1.0 / STEPS       # a position between lo and hi
	r.slider.drag_started.connect(EngineLab.remember)
	r.slider.value_changed.connect(func(v: float) -> void: EngineLab.set_value(r.name, _from_slider(r, v)); _show(r))
	r.slider.gui_input.connect(func(e: InputEvent) -> void: if _double(e): _reset_row.call_deferred(r))
	box.add_child(r.slider)
	r.number = _label(box, ""); r.number.custom_minimum_size.x = 96; r.number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT; r.number.mouse_filter = Control.MOUSE_FILTER_PASS
	if is_source:
		for f: Array in [["Out", "Heard in the outside views"], ["Cab", "Heard in the cockpit"]]:
			var b := _button(box, f[0], f[1], Callable(), true); r.flags[f[0]] = b; b.button_pressed = true
			b.toggled.connect(func(on: bool) -> void: EngineLab.remember(); EngineLab.set_value(r.name + f[0], 1.0 if on else 0.0))
	r.reset = _button(box, "Reset", "Back to the default", _reset_row.bind(r))
	r.tip = "%s\n\n%s ... %s, default " % [d[6], _text(r, lo), _text(r, hi)]; r.tip_end = "\nBuilds the engine anew, 0.3 s after the slider rests" if rebuilds else ""
	rows.append(r)

func _double(e: InputEvent) -> bool:
	return e is InputEventMouseButton and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and (e as InputEventMouseButton).double_click

func _reset_row(r: Row) -> void:
	EngineLab.remember(); EngineLab.set_value(r.name, EngineLab.default_of(r.name))
	if not r.flags.is_empty():
		for f in ["mute", "solo"]: EngineLab.set_flag(r.name, f, false)
		for f in ["Out", "Cab"]: EngineLab.set_value(r.name + f, 1.0)

## The slider's position and the value. Levels (0 upwards, far beyond 1) and the like: a square, so 100 % is not at the edge.
func _from_slider(r: Row, p: float) -> float:
	if r.direct: return p
	var lo := EngineLab.lo(r.name); var hi := EngineLab.hi(r.name)
	if r.log_scale: return lo * pow(hi / lo, p)
	return lo + (hi - lo) * (p * p if _square(r) else p)

func _to_slider(r: Row, v: float) -> float:
	if r.direct: return v
	var lo := EngineLab.lo(r.name); var hi := EngineLab.hi(r.name)
	if r.log_scale: return log(v / lo) / log(hi / lo)
	var p := (v - lo) / (hi - lo); return sqrt(p) if _square(r) else p

func _square(r: Row) -> bool:
	return EngineLab.lo(r.name) == 0.0 and EngineLab.hi(r.name) >= 4.0 * maxf(EngineLab.default_of(r.name), 0.01)

func _text(r: Row, v: float) -> String:
	return ("%.*f %s" % [int(r.def[4]), v * float(r.def[3]), r.def[2]]).strip_edges()

func _show(r: Row) -> void:
	var v := EngineLab.value(r.name); var c := EngineLab.is_changed(r.name)
	r.slider.set_value_no_signal(_to_slider(r, v)); r.number.text = _text(r, v)
	for f: String in r.flags:
		var on: bool = EngineLab.flag(r.name, f) if f in ["mute", "solo"] else EngineLab.value(r.name + f) > 0.5
		(r.flags[f] as Button).set_pressed_no_signal(on)
		(r.flags[f] as Button).modulate = (Color(1, 0.45, 0.4) if f == "mute" else GOLD) if on and f in ["mute", "solo"] else (Color.WHITE if on or f in ["mute", "solo"] else Color(1, 0.45, 0.4))
		c = c or on != (f in ["Out", "Cab"])
	r.label.add_theme_color_override("font_color", CHANGED if c else Color(0.92, 0.92, 0.92)); r.number.add_theme_color_override("font_color", CHANGED if c else DIM)
	r.label.tooltip_text = r.tip + _text(r, EngineLab.default_of(r.name)) + r.tip_end; r.slider.tooltip_text = r.label.tooltip_text
	r.reset.modulate.a = 1.0 if c else 0.0; r.reset.disabled = not c
	r.box.visible = c or not only_changed.button_pressed
	if not r.flags.is_empty(): r.slider.modulate.a = 1.0 if EngineLab.heard(r.name) else 0.35

func _process(_dt: float) -> void:
	EngineLab.poll()                                   # also while the game is paused (no tick runs)
	if variant_select != null and variant_select.selected != CarSound.live_variant - 1: variant_select.select(CarSound.live_variant - 1)
	if not visible: return
	if EngineLab.message != "": _say(EngineLab.message, 8000); EngineLab.message = ""
	if _message_until > 0 and Time.get_ticks_msec() > _message_until: _message_until = 0; status.text = ""
	var mix := {}
	for n: String in EngineLab.MIX: mix[n] = EngineLab.value(n)
	if _seen == EngineLab.rev and mix == _mix_seen: return
	if mix != _mix_seen: EngineLab._touch()            # the panel's sliders: into the file too
	_seen = EngineLab.rev; _mix_seen = mix
	for r in rows: _show(r)
	for k in folds.size():
		var n := 0
		for d: Array in EngineParams.GROUPS[k][2]:
			for r in rows: if r.name == d[0] and not r.reset.disabled: n += 1
		folds[k].title = String(EngineParams.GROUPS[k][0]) + ("  (%d changed)" % n if n > 0 else "")
		folds[k].visible = n > 0 or not only_changed.button_pressed
	start.select(CarSound.live_variant - 1); undo_btn.disabled = EngineLab.undo_stack.is_empty()
	ab.disabled = EngineLab.stored.is_empty(); ab.text = "A / B" if EngineLab.stored.is_empty() else ("A / B: you hear the stored one" if EngineLab.hears_stored else "A / B: you hear yours")

func _say(t: String, ms := 6000) -> void:
	status.text = t; status.tooltip_text = t; _message_until = Time.get_ticks_msec() + ms

func _fill_presets(pick: String) -> void:
	presets.clear()
	for n: String in EngineLab.presets: presets.add_item(n)
	presets.select(EngineLab.presets.keys().find(pick)); presets.disabled = EngineLab.presets.is_empty()

func _dragged(e: InputEvent, what: int) -> void:
	if e is InputEventMouseButton and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_drag = what if (e as InputEventMouseButton).pressed else 0
		if _drag == 0:
			_keep_window()
	elif e is InputEventMouseMotion and _drag == what:
		if what == 1: position += (e as InputEventMouseMotion).relative
		else: size += (e as InputEventMouseMotion).relative
		_keep_inside()

func _keep_inside() -> void:
	var screen := get_viewport_rect().size
	size = size.clamp(MIN_SIZE, screen); position = position.clamp(Vector2(80.0 - size.x, 0.0), screen - Vector2(80.0, 30.0))
