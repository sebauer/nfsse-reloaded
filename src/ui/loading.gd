## Loading overlay and the stepping of main.gd's loads (Reloaded's own; docs/SETUP.md "Loading"). A load (main.gd
## run_load: program start with a track or opponents, track or variant change, "Configure Race…" → "Start race", the
## rubber band panel's profile rebuild) is split into steps (the track, the player's car, per opponent its model and
## sound, its calibration, racing line + speed profile and the two rubber band profiles); before a step that is not
## cached main.gd yields to the engine (step()), so this overlay draws: a bar (steps done / planned, weighted by their
## measured cost) and the current step's text. While a stepped load runs main.gd pauses the scene tree: no physics
## ticks, no input on the car, no panel control (a second load request is ignored), the race countdown starts after it.
## Headless (the verify scripts) loads in one go as before (`stepping` false: step() never yields, nothing is shown),
## unless main.gd's load_stepped is forced (`--loadsteps`, verify/race_setup.gd).
## Drawn in the HUD's style (results.gd): its font (Copperplate CC Bold, slanted), yellow and grey, a dark panel with the
## bar's grey frame, centred in the 640x480 frame scaled like the HUD (GameHud._frame). It shows only once the load
## runs longer than SHOW_AFTER or a step is known to be slow (not cached), so short loads do not flash it.
class_name Loading
extends CanvasLayer

const SHOW_AFTER := 0.2            # s: a load shorter than this never shows the overlay
const YIELD_GAP := 0.1             # s: a cached (fast) step yields only after this long without a drawn frame
const PANEL := Vector2(400.0, 92.0)   # panel size (640x480 units), centred
const PAD := 16.0
const BAR_H := 12.0
const TITLE_SIZE := 18.0
const FONT_SIZE := 13.0
const BG := Color(0.0, 0.0, 0.0, 0.78)
const DIM := Color(0.0, 0.0, 0.0, 0.35)   # over the (frozen) 3D view
const WHITE := Color(0.92, 0.92, 0.92)

var active := false                # a load runs (main.gd run_load)
var stepping := false              # this load yields between its steps (else it runs in one go, nothing drawn)
var total := 0.0                   # planned weight of the load's steps (plan())
var done := 0.0                    # weight of the steps finished
var text := ""                     # the current step
var steps := 0                     # steps announced in this load
var yields := 0                    # ... of them with a drawn frame before
var shot_step := -1                # --shotload=<n>: save the window at step n (1 = the first) to shot_path
var shot_path := ""
var shot_taken := false
var _pending := 0.0                # weight of the running step (done once the next one starts)
var _t0 := 0
var _t_yield := 0
var _view: Control
var _font: FontVariation

func _ready() -> void:
	layer = 100                     # over the HUD, the results table and the panels
	process_mode = Node.PROCESS_MODE_ALWAYS
	_view = Control.new(); _view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.draw.connect(_draw_view); add_child(_view)
	_font = FontVariation.new(); _font.base_font = load(GameHud.FONT_PATH); _font.variation_embolden = GameHud.FONT_BOLD
	_font.variation_transform = Transform2D(Vector2(1.0, GameHud.FONT_SLANT), Vector2(0.0, 1.0), Vector2.ZERO)
	visible = false

## A new load: `stepping_` = yield between the steps (main.gd load_stepped).
func begin(stepping_: bool) -> void:
	active = true; stepping = stepping_
	total = 0.0; done = 0.0; _pending = 0.0; text = ""; steps = 0; yields = 0
	_t0 = Time.get_ticks_msec(); _t_yield = _t0
	visible = false

## More planned work (weight ~ seconds when not cached) for the bar.
func plan(weight: float) -> void:
	total += weight

## The next step: `text`, its weight, `slow` = not cached (it will take a while: yield first and show the overlay).
## Yields one frame (the overlay draws with this text) when stepping and the step is slow or the last drawn frame is
## YIELD_GAP old; otherwise returns at once. Await it (a coroutine only when it yields).
func step(text_: String, weight: float, slow := true) -> void:
	if not active: return
	done += _pending; _pending = weight; text = text_; steps += 1
	if done + _pending > total: total = done + _pending
	if not stepping: return
	var now := Time.get_ticks_msec()
	var shoot := steps == shot_step and not shot_taken
	if not (slow or shoot or now - _t_yield >= YIELD_GAP * 1000.0): return
	if slow or now - _t0 >= SHOW_AFTER * 1000.0 or shoot: visible = true
	_view.queue_redraw()
	yields += 1
	if shoot:
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		if img != null: img.save_png(shot_path)
		print("Loading: step %d \"%s\" saved to %s" % [steps, text, shot_path])
		shot_taken = true
	else:
		await get_tree().process_frame
	_t_yield = Time.get_ticks_msec()

## The load is done: hidden. Returns its time in ms.
func end() -> int:
	active = false; visible = false; done = total; _pending = 0.0
	return Time.get_ticks_msec() - _t0

func progress() -> float:
	return clampf(done / total, 0.0, 1.0) if total > 0.0 else 0.0

func _draw_view() -> void:
	var w := _view.get_viewport_rect().size
	var k := minf(w.x / GameHud.ART_SIZE.x, w.y / GameHud.ART_SIZE.y)
	_view.draw_rect(Rect2(Vector2.ZERO, w), DIM)
	var sz := PANEL * k
	var o := (w - sz) * 0.5
	_view.draw_rect(Rect2(o, sz), BG)
	_view.draw_rect(Rect2(o, sz), GameHud.GREY, false, maxf(2.0 * k, 1.0))
	var y := PAD + 18.0
	_text(o, Vector2(PAD, y), "LOADING", TITLE_SIZE, GameHud.YELLOW, 0, k)
	_text(o, Vector2(PANEL.x - PAD, y), "%d %%" % roundi(progress() * 100.0), FONT_SIZE, GameHud.GREY, 1, k)
	y += 12.0
	var bar := Rect2(o + Vector2(PAD, y) * k, Vector2(PANEL.x - 2.0 * PAD, BAR_H) * k)
	_view.draw_rect(bar, GameHud.GREY, false, maxf(1.0 * k, 1.0))
	var fill := bar.grow(-2.0 * k)
	fill.size.x *= progress()
	if fill.size.x > 0.0: _view.draw_rect(fill, GameHud.YELLOW)
	_text(o, Vector2(PAD, y + BAR_H + 22.0), text, FONT_SIZE, WHITE, 0, k)

## Text with its baseline at p (640x480 units from the panel's corner o): align 0 left, 1 right.
func _text(o: Vector2, p: Vector2, t: String, size: float, col: Color, align: int, k: float) -> void:
	if t == "": return
	var fs := maxi(roundi(size * k), 6)
	var tw := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var x := o.x + p.x * k - (tw if align == 1 else 0.0)
	_view.draw_string(_font, Vector2(x, o.y + p.y * k), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
