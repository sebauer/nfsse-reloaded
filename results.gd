## Results table after the player's finish (Reloaded's own; the game shows its results in the menus, not ported):
## place, car, total time, gap to the winner and, on circuits, the best lap of every racer, from the race's standings
## (race_order.gd). Cars still racing are listed in their current place as running (lap x/y on circuits) and get
## their time when they finish. Drawn over the 3D view in the HUD's style: the HUD's font (Copperplate CC Bold,
## slanted like the bar's labels), its yellow and grey, on a dark panel with the bar's grey frame, in the 640x480
## frame scaled like the HUD (GameHud._frame); the columns are as wide as their widest text (layout()), the panel as
## wide as the columns. main.gd opens it when the player finishes; Enter, Escape or the numpad Enter close it, as do
## Cancel Race, R (restart) and a new race.
class_name RaceResults
extends Control

const ROW_H := 22.0                # row pitch (640x480 units)
const TOP := 64.0                  # panel top (below the bar, 32 rows)
const PAD := 14.0                  # above the title, below the hint
const SIDE := 18.0                 # left and right of the columns
const GAP := 16.0                  # between two columns
const FONT_SIZE := 14.0            # text size on the 640x480 screen
const TITLE_SIZE := 22.0
const BG := Color(0.0, 0.0, 0.0, 0.78)
const WHITE := Color(0.92, 0.92, 0.92)
const ALIGN := [1, 0, 1, 1, 1]     # per column: 0 left, 1 right (place, car, time, gap, best lap)

var race: RaceOrder
var track_title := ""
var _font: FontVariation

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_font = FontVariation.new(); _font.base_font = load(GameHud.FONT_PATH); _font.variation_embolden = GameHud.FONT_BOLD
	_font.variation_transform = Transform2D(Vector2(1.0, GameHud.FONT_SLANT), Vector2(0.0, 1.0), Vector2.ZERO)

func open() -> void:
	visible = true; queue_redraw()

func close() -> void:
	visible = false

func _process(_dt: float) -> void:
	if visible: queue_redraw()                 # cars still racing finish meanwhile

func _input(event: InputEvent) -> void:
	if not visible: return
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo: return
	if k.physical_keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_ESCAPE]:
		close(); get_viewport().set_input_as_handled()

## The rows: [place, car, time, gap, best lap, colour] per racer in race order.
func rows() -> Array:
	var out: Array = []
	if race == null: return out
	var circuit := race.road != null and race.road.closed
	var win := race.order[0].finish if not race.order.is_empty() and race.order[0].finished() else -1.0
	for e: RaceOrder.Racer in race.order:
		var name := RaceOrder.car_title(e.id) + (" (you)" if e.slot == 0 else "")
		var t := ""; var gap := ""; var col := GameHud.YELLOW if e.slot == 0 else WHITE
		if e.finished():
			t = RaceOrder.time_text(e.finish)
			gap = "" if e.place == 1 or win < 0.0 else RaceOrder.gap_text(e.finish - win)
		else:
			t = "running"
			if circuit: gap = "lap %d/%d" % [clampi(e.lap, 1, race.laps), race.laps]
			col = GameHud.GREY if e.slot != 0 else col
		var best := RaceOrder.time_text(e.best_lap()) if circuit else ""
		out.append([str(e.place), name, t, gap, best, col])
	return out

func _heads() -> Array:
	var circuit := race != null and race.road != null and race.road.closed
	return ["", "Car", "Time", "Gap", "Best lap" if circuit else ""]

func _sub() -> String:
	var circuit := race != null and race.road != null and race.road.closed
	return track_title + (("   %d lap%s" % [race.laps, "" if race.laps == 1 else "s"]) if circuit else "")

## The table's geometry in 640x480 units: {x: column start per column, w: column width, width: the panel's}. Each column
## is as wide as its widest text (header or row, measured in the font at size `k`), GAP between them, SIDE outside.
func layout(rs: Array, k: float) -> Dictionary:
	var heads := _heads()
	var cw := PackedFloat32Array(); cw.resize(ALIGN.size())
	for c in ALIGN.size():
		cw[c] = _width(str(heads[c]), FONT_SIZE - 2.0, k)
		for r: Array in rs: cw[c] = maxf(cw[c], _width(str(r[c]), FONT_SIZE, k))
	var xs := PackedFloat32Array(); xs.resize(ALIGN.size())
	var x := SIDE
	for c in ALIGN.size():
		xs[c] = x
		if cw[c] > 0.0: x += cw[c] + GAP
	var width := maxf(x - GAP + SIDE, SIDE * 2.0 + _width("RACE RESULTS", TITLE_SIZE, k) + GAP + _width(_sub(), FONT_SIZE, k))
	return {"x": xs, "w": cw, "width": width}

func _draw() -> void:
	if race == null: return
	var w := get_viewport_rect().size
	var k := minf(w.x / GameHud.ART_SIZE.x, w.y / GameHud.ART_SIZE.y)
	var rs := rows()
	var lay := layout(rs, k)
	var bw: float = lay.width
	var o := Vector2((w.x - bw * k) * 0.5, (w.y - GameHud.ART_SIZE.y * k) * 0.5 + TOP * k)
	var h := PAD * 2.0 + 34.0 + ROW_H * (rs.size() + 1) + 18.0
	draw_rect(Rect2(o, Vector2(bw, h) * k), BG)
	draw_rect(Rect2(o, Vector2(bw, h) * k), GameHud.GREY, false, maxf(2.0 * k, 1.0))
	var y := PAD + 22.0
	_text(o, Vector2(SIDE, y), "RACE RESULTS", TITLE_SIZE, GameHud.YELLOW, 0, k)
	_text(o, Vector2(bw - SIDE, y), _sub(), FONT_SIZE, GameHud.GREY, 1, k)
	y += 12.0 + ROW_H
	var heads := _heads()
	var xs: PackedFloat32Array = lay.x; var cw: PackedFloat32Array = lay.w
	for c in ALIGN.size():
		var cx := xs[c] + (cw[c] if ALIGN[c] == 1 else 0.0)
		_text(o, Vector2(cx, y), str(heads[c]), FONT_SIZE - 2.0, GameHud.GREY, ALIGN[c], k)
	for r: Array in rs:
		y += ROW_H
		for c in ALIGN.size():
			var cx := xs[c] + (cw[c] if ALIGN[c] == 1 else 0.0)
			_text(o, Vector2(cx, y), str(r[c]), FONT_SIZE, r[5], ALIGN[c], k)
	_text(o, Vector2(bw * 0.5, h - PAD + 2.0), "Enter: close", FONT_SIZE - 3.0, GameHud.GREY, 2, k)

## Width of text `t` at `size` (640x480 units) drawn at scale k.
func _width(t: String, size: float, k: float) -> float:
	if t == "": return 0.0
	var fs := maxi(roundi(size * k), 6)
	return _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x / k

## Text with its baseline at p (640x480 units from the panel's corner o): align 0 left, 1 right, 2 centred.
func _text(o: Vector2, p: Vector2, t: String, size: float, col: Color, align: int, k: float) -> void:
	if t == "": return
	var fs := maxi(roundi(size * k), 6)
	var tw := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var x := o.x + p.x * k - (tw if align == 1 else (tw * 0.5 if align == 2 else 0.0))
	draw_string(_font, Vector2(x, o.y + p.y * k), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
