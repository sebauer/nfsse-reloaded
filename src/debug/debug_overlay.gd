## Reloaded's debug overlay (top left, F3 cycles it via hud.gd: off -> text + FPS line -> text + FPS line + graph):
## the debug text main.gd writes into `label`, the drive log's line (`log_label`) and below them the frame-time line
## and graph (fps_graph.gd), on a semi-transparent dark
## panel. The font size follows the window height so the text stays readable from 720p to 1440p; the panel and
## the graph scale with it. Shown at startup (text + FPS line); hud.gd moves it below the game HUD's top bar (`top`).
class_name DebugOverlay
extends PanelContainer

const MARGIN := 6.0              # from the window's left edge and from `top`
const PX_PER_FONT := 88.0        # window height / font size
const MIN_FONT := 9
const BG := Color(0, 0, 0, 0.6)

var label := Label.new()         # main.gd sets its text every HUD_TEXT_S while the overlay is shown
## The drive log's state right under the text (main.gd _drivelog_overlay): red "● REC" while recording, normal while
## armed; hidden while empty. Inside the panel, so it follows F3 and the font size.
var log_label := Label.new()
var fps := FpsGraph.new()
var _box := VBoxContainer.new()
var _sb := StyleBoxFlat.new()
## Screen y the panel sits below (hud.gd: the bottom of the game HUD's top bar, 0 = the window's top edge).
var top := 0.0 :
	set(v):
		if v != top: top = v; position = Vector2(MARGIN, MARGIN + top)

## 0 = off, 1 = text + FPS line (startup), 2 = text + FPS line + frame-time graph.
var mode := 1 :
	set(v):
		mode = v % 3; visible = mode > 0; fps.graph_shown = mode == 2

## F3 (hud.gd): the next state of the cycle.
func cycle() -> void:
	mode += 1

func _ready() -> void:
	position = Vector2(MARGIN, MARGIN + top)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sb.bg_color = BG
	add_theme_stylebox_override("panel", _sb)
	var box := _box; box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	label.add_theme_color_override("font_shadow_color", Color.BLACK)
	label.add_theme_constant_override("line_spacing", 0)
	log_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	log_label.visible = false
	box.add_child(label); box.add_child(log_label); box.add_child(fps)
	minimum_size_changed.connect(reset_size)          # shrink back when the text gets shorter or the graph goes
	get_viewport().size_changed.connect(_scale_font)
	_scale_font()

func _scale_font() -> void:
	var fs := maxi(MIN_FONT, roundi(get_viewport_rect().size.y / PX_PER_FONT))
	label.add_theme_font_size_override("font_size", fs)
	log_label.add_theme_font_size_override("font_size", fs)
	fps.font_size = fs
	_box.add_theme_constant_override("separation", roundi(fs * 0.3))
	_sb.set_corner_radius_all(roundi(fs * 0.35)); _sb.set_content_margin_all(roundf(fs * 0.5))
	reset_size()
