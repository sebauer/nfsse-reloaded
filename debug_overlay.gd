## Reloaded's debug overlay (top left, toggled with F2 by hud.gd): the debug text main.gd writes into `label`
## and below it the frame-time line and graph (fps_graph.gd, graph toggled with F4), on a semi-transparent dark
## panel. The font size follows the window height so the text stays readable from 720p to 1440p.
class_name DebugOverlay
extends PanelContainer

const MARGIN := 8.0              # from the window's top-left corner
const PX_PER_FONT := 70.0        # window height / font size
const MIN_FONT := 11
const BG := Color(0, 0, 0, 0.6)

var label := Label.new()         # main.gd sets its text every frame
var fps := FpsGraph.new()
var _box := VBoxContainer.new()

func _ready() -> void:
	position = Vector2(MARGIN, MARGIN)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new(); sb.bg_color = BG
	sb.set_corner_radius_all(4); sb.set_content_margin_all(6.0)
	add_theme_stylebox_override("panel", sb)
	var box := _box; box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	label.add_theme_color_override("font_shadow_color", Color.BLACK)
	label.add_theme_constant_override("line_spacing", 0)
	box.add_child(label); box.add_child(fps)
	minimum_size_changed.connect(reset_size)          # shrink back when the text gets shorter or the graph goes
	get_viewport().size_changed.connect(_scale_font)
	_scale_font()

func _scale_font() -> void:
	var fs := maxi(MIN_FONT, roundi(get_viewport_rect().size.y / PX_PER_FONT))
	label.add_theme_font_size_override("font_size", fs)
	fps.font_size = fs
	_box.add_theme_constant_override("separation", roundi(fs * 0.3))
	reset_size()
