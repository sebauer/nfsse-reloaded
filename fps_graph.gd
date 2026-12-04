## Frame-time display for Reloaded's debug overlay (debug_overlay.gd): one text line (average FPS and frame
## time over the last second, the worst frame, physics ticks per drawn frame) and below it a graph of the frame
## times of the last few seconds. Nothing from the EXE: a Reloaded tool only.
## Frame times are measured with the wall clock between two _process calls (not the smoothed `delta`), so
## spikes show as they happened. Graph: one bar per frame at its age (newest on the right), green up to the
## 60 FPS line, yellow up to the 30 FPS line, red above; the scale grows with the slowest frame in view
## (at least to show the 30 FPS line) and clips at MAX_MS, where clipped bars get a red cap.
## Key: F4 = graph on/off (the text line stays).
class_name FpsGraph
extends Control

const WINDOW_S := 5.0            # seconds of history in the graph
const AVG_S := 1.0               # the text line averages over this
const TEXT_EVERY_S := 0.25       # text refresh, so the digits can be read
const MIN_SCALE_MS := 40.0       # top of the graph at least: 25 FPS (the 30 FPS line always in view)
const MAX_MS := 100.0            # top of the graph at most; slower frames are clipped
const MS_60 := 1000.0 / 60.0
const MS_30 := 1000.0 / 30.0
const COL_OK := Color(0.35, 0.9, 0.35)
const COL_SLOW := Color(1.0, 0.8, 0.2)
const COL_BAD := Color(1.0, 0.3, 0.25)
const COL_REF := Color(1, 1, 1, 0.35)
const COL_TEXT := Color(0.85, 0.85, 0.85)

var font_size := 13 :            # set by the overlay (scales with the window height)
	set(v): font_size = v; _relayout()
var graph_shown := true :
	set(v): graph_shown = v; _relayout()
var car: CarModel                # optional: physics ticks per frame from its tick counter

var _ms := PackedFloat32Array()      # frame times, oldest first
var _ticks := PackedInt32Array()     # physics ticks in that frame
var _last_us := -1
var _last_ticks := -1
var _text := "FPS -"
var _text_age := 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_relayout()

func _input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.physical_keycode == KEY_F4: graph_shown = not graph_shown

func _relayout() -> void:
	var line := float(font_size) * 1.25
	var h := line + (_graph_size().y + 4.0 if graph_shown else 0.0)
	custom_minimum_size = Vector2(_graph_size().x, h)
	queue_redraw()

func _graph_size() -> Vector2:
	return Vector2(roundf(font_size * 24.0), roundf(font_size * 6.0))

func _process(dt: float) -> void:
	var now := Time.get_ticks_usec()
	var t := car.timer_ticks if car != null else 0
	if _last_us >= 0:
		_ms.append((now - _last_us) / 1000.0)
		_ticks.append(maxi(t - _last_ticks, 0))
		# drop what is older than the window
		var total := 0.0; var keep := _ms.size()
		for i in range(_ms.size() - 1, -1, -1):
			total += _ms[i]
			if total > WINDOW_S * 1000.0: keep = _ms.size() - 1 - i; break
		if keep < _ms.size():
			_ms = _ms.slice(_ms.size() - keep); _ticks = _ticks.slice(_ticks.size() - keep)
	_last_us = now; _last_ticks = t
	_text_age += dt
	if _text_age >= TEXT_EVERY_S or _text == "FPS -":
		_text_age = 0.0; _text = _summary()
	if is_visible_in_tree(): queue_redraw()

## "FPS 60 (avg), frame 16.7 ms, max 18.2 ms, 0.50 ticks/frame" over the last AVG_S seconds.
func _summary() -> String:
	var n := 0; var total := 0.0; var worst := 0.0; var ticks := 0
	for i in range(_ms.size() - 1, -1, -1):
		if total >= AVG_S * 1000.0: break
		total += _ms[i]; worst = maxf(worst, _ms[i]); ticks += _ticks[i]; n += 1
	if n == 0 or total <= 0.0: return "FPS -"
	var s := "FPS %d (avg), frame %.1f ms, max %.1f ms" % [roundi(n * 1000.0 / total), total / n, worst]
	if car != null: s += ", %.2f ticks/frame" % (float(ticks) / n)
	return s

func _draw() -> void:
	var font := get_theme_default_font()
	var line := float(font_size) * 1.25
	draw_string(font, Vector2(0.0, font_size), _text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, COL_TEXT)
	if not graph_shown: return
	var gs := _graph_size()
	var o := Vector2(0.0, line + 4.0)
	draw_rect(Rect2(o, gs), Color(0, 0, 0, 0.35))
	var worst := MIN_SCALE_MS
	for m in _ms: worst = maxf(worst, m)
	var top := minf(ceilf(worst * 1.1 / 10.0) * 10.0, MAX_MS)    # ms at the top edge, a round number
	var y_of := func(ms: float) -> float: return o.y + gs.y * (1.0 - minf(ms, top) / top)
	# bars: newest at the right edge, x by age
	var px_per_ms := gs.x / (WINDOW_S * 1000.0)
	var age := 0.0
	var bw := maxf(1.0, font_size / 13.0)
	for i in range(_ms.size() - 1, -1, -1):
		var m := _ms[i]
		var x := o.x + gs.x - age * px_per_ms - bw
		if x < o.x: break
		var c := COL_OK if m <= MS_60 * 1.05 else (COL_SLOW if m <= MS_30 * 1.05 else COL_BAD)
		var y: float = y_of.call(m)
		draw_rect(Rect2(x, y, bw, o.y + gs.y - y), c)
		if m > top: draw_rect(Rect2(x - bw, o.y, bw * 3.0, 3.0), COL_BAD)
		age += m
	# reference lines and labels
	var small := maxi(font_size - 3, 8)
	for r in [[MS_60, "60"], [MS_30, "30"]]:
		var y: float = y_of.call(r[0])
		draw_line(Vector2(o.x, y), Vector2(o.x + gs.x, y), COL_REF, 1.0)
		draw_string(font, Vector2(o.x + 2.0, y - 2.0), r[1] + " FPS", HORIZONTAL_ALIGNMENT_LEFT, -1, small, COL_REF)
	draw_string(font, Vector2(o.x + gs.x - small * 4.0, o.y + small), "%d ms" % int(top),
			HORIZONTAL_ALIGNMENT_LEFT, -1, small, COL_REF)
