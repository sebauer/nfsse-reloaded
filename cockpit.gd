## The game's cockpit view (camera mode 0) drawn over the 3D view: dashboard, steering wheel frames, needles,
## digital speedometer, gear lever animation, radar detector lights and the rear-view mirror.
## How the EXE does it: toolkit/docs/EXE.md "Cockpit view" (static reading of the code, not compared in game).
##
## The art comes from the game's cockpit archives, exported with
## `python3 toolkit/nfsse/dash.py export <game>/SIMDATA/DASH cars/dash` (EA data, ignored by git):
## res://cars/dash/<CAR>/<CAR>.json plus one PNG per shape, all positions in 640x480 screen pixels.
## The PNGs are read directly (Image.load_from_file), so they need no import by the editor.
##
## The 640x480 picture is drawn at 4:3, centred and as large as the window allows; the strips beside it
## (or above and below it) get BORDER_COLOR. The 3D view behind it uses the whole window.
class_name Cockpit
extends Control

const DASH_DIR := "res://cars/dash"
const ART_SIZE := Vector2(640, 480)
## Neutral colour of the strips beside the 4:3 dashboard on a wider (or taller) window. Not from the game.
const BORDER_COLOR := Color(0.06, 0.06, 0.07)
## Filter for the upscaled 640x480 art. Linear: smooth at any window size (the game shows the pixels 1:1).
const ART_FILTER := CanvasItem.TEXTURE_FILTER_LINEAR
## Reloaded has no police cars, so the radar detector (0x30214, level [0xa814] 0..6 from the distance to
## a police car in track segments, 0x80164) always shows level 0: every light dark.
const RADAR_LEVEL := 0
## Speedometer in mph: the English art has mph dials and the game's metric switch ([0x7d140]) only changes
## the scale to 20 km/h per dial step (0x2ff44); Reloaded keeps the dial's own unit.
const MPH_PER_MPS := 0x23d70 / 65536.0   # 2.24 (0x2fd8a)

var info := {}                 # the car's JSON, empty = no cockpit
var tex := {}                  # shape name -> ImageTexture
var car: CarModel
var mirror_texture: Texture2D  # the rear view (a SubViewport of main.gd), drawn into the mirror rectangle
var car_name := ""
var hint := ""                 # why there is no cockpit (status line), "" = fine
## The game's map is on (GameHud.map_on, [0x4b988]). FACT (static reading): the gear lever routine 0x2e4f0 returns
## at once while it is set (0x2e522), so the lever is not animated; the map (hud.gd, drawn over this overlay at
## (518, 304)) covers its gate anyway.
var map_on := false
var _gear_now := 0             # car +0x3ed as last seen
var _gear_from := 0            # car +0x41d: the gear before the last change (0x40c55)

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = ART_FILTER

## Loads the cockpit of a car (PBS name, e.g. DVIPER). Returns "" or the reason why there is none.
func load_car(c: CarModel, name: String) -> String:
	car = c; car_name = name.trim_suffix("_tuned")
	info = {}; tex.clear(); hint = ""
	_gear_now = car.gear; _gear_from = car.gear
	var path := "%s/%s/%s.json" % [DASH_DIR, car_name, car_name]
	if not FileAccess.file_exists(path):
		hint = "No cockpit for %s (%s missing):\npython3 toolkit/nfsse/dash.py export <game>/SIMDATA/DASH cars/dash" % [
			car_name, ProjectSettings.globalize_path(path)]
		return hint
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY:
		hint = "Cannot read cockpit JSON: " + path; return hint
	var shapes: Dictionary = (data as Dictionary).get("shapes", {})
	for n in shapes:
		var s: Dictionary = shapes[n]
		var file := "%s/%s/%s" % [DASH_DIR, car_name, str(s.get("file", ""))]
		var img := Image.load_from_file(ProjectSettings.globalize_path(file))
		if img == null or img.is_empty():
			hint = "Cockpit image missing: " + file; return hint
		img.fix_alpha_edges()   # transparent texels take their neighbours' colour: no fringe when filtered
		tex[n] = ImageTexture.create_from_image(img)
	info = data
	queue_redraw()
	return ""

func loaded() -> bool:
	return not info.is_empty()

## The window (the viewport; this control covers all of it).
func screen_size() -> Vector2:
	return get_viewport_rect().size if is_inside_tree() else size

## The 4:3 rectangle of the 640x480 art in the window.
func art_rect() -> Rect2:
	var w := screen_size()
	var sz := ART_SIZE * minf(w.x / ART_SIZE.x, w.y / ART_SIZE.y)
	return Rect2((w - sz) * 0.5, sz)

## The mirror rectangle in window pixels (640x480 corners inclusive, toolkit/docs/FORMATS.md).
func mirror_rect() -> Rect2:
	if not loaded(): return Rect2()
	var r: Array = (info["mirror"] as Dictionary)["rect"]
	var a := art_rect(); var k := a.size.x / ART_SIZE.x
	return Rect2(a.position + Vector2(float(r[0]), float(r[1])) * k,
			Vector2(float(r[2]) - float(r[0]) + 1.0, float(r[3]) - float(r[1]) + 1.0) * k)

func _process(_dt: float) -> void:
	if car != null and car.gear != _gear_now: _gear_from = _gear_now; _gear_now = car.gear
	if visible and loaded(): queue_redraw()

func _draw() -> void:
	var a := art_rect(); var w := screen_size()
	# borders beside (or above and below) the 4:3 picture
	if a.position.x > 0.0:
		draw_rect(Rect2(0, 0, a.position.x, w.y), BORDER_COLOR)
		draw_rect(Rect2(a.end.x, 0, w.x - a.end.x, w.y), BORDER_COLOR)
	if a.position.y > 0.0:
		draw_rect(Rect2(0, 0, w.x, a.position.y), BORDER_COLOR)
		draw_rect(Rect2(0, a.end.y, w.x, w.y - a.end.y), BORDER_COLOR)
	if not loaded() or car == null: return
	var k := a.size.x / ART_SIZE.x
	draw_set_transform(a.position, 0.0, Vector2(k, k))     # from here on: 640x480 art coordinates
	# rear-view mirror (0x5b040 blits it before the dashboard is drawn over it); left and right swapped
	if mirror_texture != null:
		var r: Array = (info["mirror"] as Dictionary)["rect"]
		var mr := Rect2(float(r[0]), float(r[1]), float(r[2]) - float(r[0]) + 1.0, float(r[3]) - float(r[1]) + 1.0)
		draw_set_transform(a.position + Vector2(mr.end.x, mr.position.y) * k, 0.0, Vector2(-k, k))
		draw_texture_rect(mirror_texture, Rect2(Vector2.ZERO, mr.size), false)
		draw_set_transform(a.position, 0.0, Vector2(k, k))
	_shape_at("dash", Vector2.ZERO)
	# steering wheel frame by |steering| (car +0x18, 0x31789), side by its sign; the game's negative = left,
	# Reloaded's steer is positive to the left
	var wheel: Dictionary = info["wheel"]
	var limits: Array = wheel["limits"]
	var st := absf(car.steer); var f := 0
	while f < limits.size() and st >= float(limits[f]): f += 1
	var side: Dictionary = wheel["left" if car.steer > 0.0 else "right"]
	_shape(str((side["wheel"] as Array)[f]))
	# gauge faces over the wheel, then the needles, then the parts of the wheel that cover the gauges (0x31a0b)
	_shape("tach"); _shape("sped")
	_tach(); _speedo()
	_shape(str((side["tach"] as Array)[f])); _shape(str((side["speedo"] as Array)[f]))
	_gear_lever()
	_lights()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## A shape at its own position (header +0xc/+0xe).
func _shape(n: String) -> void:
	if not tex.has(n): return
	var s: Dictionary = (info["shapes"] as Dictionary)[n]
	draw_texture(tex[n], Vector2(float(s["x"]), float(s["y"])))

func _shape_at(n: String, p: Vector2) -> void:
	if tex.has(n): draw_texture(tex[n], p)

## A shape centred on p the way 0x2e6b2 does it: p - (w / 2, h / 2) in whole pixels.
func _shape_centred(n: String, p: Vector2i) -> void:
	if not tex.has(n): return
	var s: Dictionary = (info["shapes"] as Dictionary)[n]
	_shape_at(n, Vector2(p - Vector2i(int(s["w"]) / 2, int(s["h"]) / 2)))

static func _pt(v: Variant) -> Vector2:
	var a: Array = v
	return Vector2(float(a[0]), float(a[1]))

## Needle from the centre to a point between two tips (0x2fc40): the tips are one dial step apart.
## The game interpolates in whole pixels; Reloaded in floats (the art is drawn larger).
func _needle_tip(tips: Array, value: float) -> Vector2:
	var i := clampi(int(floorf(value)), 0, tips.size() - 1)
	var j := mini(i + 1, tips.size() - 1)
	return _pt(tips[i]).lerp(_pt(tips[j]), clampf(value - float(i), 0.0, 1.0))

## A needle as 0x8b195 draws it: a quad from (x0, y0) to (x1, y1), `width` pixels wide at both ends,
## widened along x for a steep line and along y for a flat one.
func _needle(p0: Vector2, p1: Vector2) -> void:
	var n: Dictionary = info["needle"]
	var rgb: Array = n["rgb"]
	var col := Color8(int(rgb[0]), int(rgb[1]), int(rgb[2]))
	var h := float(n["width"]) * 0.5
	var d := p1 - p0
	var o := Vector2(h, 0) if absf(d.y) > absf(d.x) else Vector2(0, h)
	draw_colored_polygon(PackedVector2Array([p0 - o, p0 + o, p1 + o, p1 - o]), col)

func _tach() -> void:
	var t: Dictionary = info["tach"]
	var tips: Array = t["tips"]
	if tips.is_empty(): return
	var rpm := minf(float(car.rpm), float(car.p.get("redline", 6000.0)) + float(t["rpm_over_redline"]))
	_needle(_pt(t["centre"]), _needle_tip(tips, rpm / float(t["rpm_step"])))

func _speedo() -> void:
	var s: Dictionary = info["speedo"]
	var mph := absf(car.v_long) * MPH_PER_MPS
	if bool(s["analog"]):
		var tips: Array = s["tips"]
		if not tips.is_empty(): _needle(_pt(s["centre"]), _needle_tip(tips, mph / float(s["mph_step"])))
		return
	# digital (0x2fdb6): three digits from the left, leading zeros blank except the last digit
	var dg: Dictionary = s["digital"]
	var digits: Array = dg["digits"]
	var v := int(mph); var x := int(dg["x"]); var lead := true
	for k in 3:
		var dv := (v / int(pow(10, 2 - k))) % 10
		var n := str(dg["blank"]) if dv == 0 and k < 2 and lead else str(digits[dv])
		if n != str(dg["blank"]): lead = false
		_shape_at(n, Vector2(x, int(dg["y"])))
		x += int(dg["step"])

## Gear lever (0x2e4f0): only while the counter car +0x421 runs (16 at a gear change); else the dashboard
## picture shows the lever at rest (shape 'gbak' is a copy of that part of it). Gate points: 0 = R, 1 = N
## (also the pivot), 2.. = gears. Path: old gear (counter 16..14), across to the neutral row (13), along it
## to the new gear's column (12, where the counter waits for the clutch), into the new gear (11..1).
func _gear_lever() -> void:
	var c := car.shift_anim
	if c <= 0 or map_on: return
	var g: Dictionary = info["gear"]
	var pts: Array = g["points"]
	if pts.size() < 2: return
	var to := clampi(car.gear + 2, 0, pts.size() - 1)
	var from := clampi(_gear_from + 2, 0, pts.size() - 1)
	var pv := Vector2i(_pt(pts[1]))
	var knob := Vector2i(_pt(pts[to]))
	if c >= 14: knob = Vector2i(_pt(pts[from]))
	elif c == 13: knob = Vector2i(int(_pt(pts[from]).x), pv.y)
	elif c == 12: knob = Vector2i(int(_pt(pts[to]).x), pv.y)
	_shape(str(g["gate"]))
	var boot: Array = g["boot"]
	if boot.size() == 3 and tex.has(str(g["knob"])):
		# leather boot in three sizes and the knob, spread from the pivot to 3/4 of the way to the knob position
		var step := Vector2i((knob.x - pv.x) / 4, (knob.y - pv.y) / 4)   # sar 2 rounded towards zero
		var parts: Array = boot + [g["knob"]]
		for i in parts.size(): _shape_centred(str(parts[i]), pv + step * i)
	else:
		_shape_centred(str(g["knob"]), knob)

## Radar detector (0x30214): big light at p2, five small ones at p3..p7; lit up to the level.
func _lights() -> void:
	var l: Dictionary = info["lights"]
	_shape_at(str(l["big_on"] if RADAR_LEVEL > 0 else l["big_off"]), _pt(l["big"]))
	var small: Array = l["small"]
	for i in small.size():
		_shape_at(str(l["small_on"] if i < RADAR_LEVEL else l["small_off"]), _pt(small[i]))
