## Reloaded's debug track map (F4, on at startup, `--nodebugmap` hides it): the whole track over the 3D view, for
## balancing the AI. No background panel: the road is a light line with a dark outline, every car a dot with a dark
## rim, so both stay readable on bright and dark scenery. Placed at the left: below the debug text block (F3,
## debug_overlay.gd; else below the game HUD's bar) and above the game HUD's tachometer (bottom left; the strip ends
## above it). Open roads: a tall strip down the left edge; circuits: a compact square. The track is turned to fit
## the space (the angle with the largest scale, in TURN_STEP steps) and drawn once into a child canvas item; only
## the dots and labels are redrawn per frame, and nothing runs while the map is hidden.
## Cars: main.gd passes a list of entries, one per CarModel: {car: CarModel, kind: "player" / "opponent" /
## "traffic" / "police", colour: Color (optional)}. The nearest opponent ahead and behind the player (along the
## road; circuits: the shorter way round) get a label with the gap in metres and the speed in km/h.
##
## Colours. The game's map (0x31cb4) draws car slot i in a fixed palette index from the table [0x5d5e8] (set at
## 0x55c6e: slots 0..7 = 245, 248, 240, 250, white, 249, 252, 251), not from the car's paint; with police on
## (`[0x4dd08]`, head-to-head) the police car (slot 2) blinks between the slot-0 colour and index 252 every 5 map
## draws. The RGB of those race-palette entries was not traced (they are not in MASKHI.FSH's palettes). So here a
## car's dot uses the dominant colour of its paint instead (an assumption, PAINT_*): the mean of the "paint" texels
## of the model's top-view texture `topv` (material map, CarMesh.class_image; without a map all opaque texels),
## brightened to at least PAINT_MIN_VALUE. The player has a larger dot with a white ring.
class_name DebugMap
extends Control

const MARGIN := 8.0                 # from the window's left edge, the text block above and the tachometer below
const STRIP_WIDTH := 0.2            # open roads: the strip's width as a share of the window width
const CIRCUIT_SIZE := 0.34          # circuits: the square's side as a share of the window height
const TURN_STEP := 3                # degrees between the tried turns of the track
const LINE_W := 2.0                 # px at 900 rows (all sizes scale with the window height / REF_H)
const REF_H := 900.0
const DOT_R := 4.0
const PLAYER_R := 5.5
const LINE_COLOR := Color(0.92, 0.92, 0.92)
const OUTLINE := Color(0, 0, 0, 0.75)
const START_COLOR := Color(0.3, 1.0, 0.3)
const FINISH_COLOR := Color(1.0, 0.3, 0.3)
const PAINT_TEX := "topv"
const PAINT_MIN_VALUE := 0.7
const FALLBACK := {"player": Color(1, 1, 1), "opponent": Color(1, 0.6, 0.1), "traffic": Color(0.6, 0.6, 0.6),
		"police": Color(0.3, 0.5, 1)}

var debug_box: Control              # main.gd: the debug overlay (its bottom is the map's top while it is shown)
var hud: GameHud                    # main.gd: the game HUD (bar bottom, tachometer)
var road: TrackRoad
var entries: Array = []             # [{car, kind, colour?}], main.gd per frame while shown

var _arc := PackedFloat32Array()    # distance along the road from node 0 to node i (m)
var _length := 0.0                  # circuits: one lap (m); open roads: to the last node
var _track := Control.new()         # the cached track line
var _key := []                      # road and rect the cached line was built for
var _xf := Transform2D.IDENTITY     # world (x, z) -> map pixels
var _colours := {}                  # car name -> paint colour

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_track.show_behind_parent = true          # the dots and labels over the line and the marks
	add_child(_track)
	_track.draw.connect(_draw_track)
	visibility_changed.connect(func() -> void: set_process(visible))
	set_process(visible)

func _input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.physical_keycode == KEY_F4: visible = not visible

func _process(_dt: float) -> void:
	var r := _area()
	if road == null or r.size.x < 20.0 or r.size.y < 20.0:
		_track.visible = false; queue_redraw(); return
	_track.visible = true
	var key := [road, r]
	if key != _key:
		_key = key
		_build(r)
		_track.queue_redraw()
	queue_redraw()

## Screen rectangle of the map: left edge, below the debug text (or the HUD bar), above the tachometer.
func _area() -> Rect2:
	var vp := get_viewport_rect().size
	var top := hud.bar_bottom() if hud != null else 0.0
	if debug_box != null and debug_box.visible: top = debug_box.position.y + debug_box.size.y
	top += MARGIN
	var bottom := vp.y - MARGIN
	var tach := _tach_top()
	if tach >= 0.0: bottom = minf(bottom, tach - MARGIN)
	if road != null and road.closed:
		var side := minf(vp.y * CIRCUIT_SIZE, bottom - top)
		return Rect2(MARGIN, top, side, side)
	return Rect2(MARGIN, top, vp.x * STRIP_WIDTH, bottom - top)

## Screen y of the top of the game HUD's tachometer (hud.gd _draw: scaled about its bottom-left corner), -1 = none.
func _tach_top() -> float:
	if hud == null or not hud.visible or not hud.exterior or not hud.tex.has("tach"): return -1.0
	var f := hud._frame(); var k: float = f[0]; var o: Vector2 = f[1]
	var ts: Dictionary = hud.info["tach"]; var es := hud.element_scale
	var y := float(ts["y"]); var h := float(ts["h"])
	return o.y + (y + h) * (1.0 - es) * k + y * k * es

## Arc lengths and the turn / scale that fits the track into `r`.
func _build(r: Rect2) -> void:
	_arc.resize(road.count); _arc[0] = 0.0
	for i in range(1, road.count): _arc[i] = _arc[i - 1] + road.pos[i].distance_to(road.pos[i - 1])
	_length = _arc[road.count - 1] + (road.pos[0].distance_to(road.pos[road.count - 1]) if road.closed else 0.0)
	var best := -1.0
	for deg in range(0, 180, TURN_STEP):
		var t := Transform2D(deg_to_rad(deg), Vector2.ZERO)
		var lo := Vector2(INF, INF); var hi := -lo
		for p in road.pos:
			var q := t * Vector2(p.x, -p.z)       # Reloaded heading 0 = +z: up on the map at turn 0
			lo = lo.min(q); hi = hi.max(q)
		var s := minf(r.size.x / maxf(hi.x - lo.x, 1.0), r.size.y / maxf(hi.y - lo.y, 1.0))
		if s > best:
			best = s
			var c := (lo + hi) * 0.5
			_xf = Transform2D(0.0, Vector2(s, s), 0.0, r.get_center() - c * s) * t

func _map(p: Vector2) -> Vector2:
	return _xf * Vector2(p.x, -p.y)

func _k() -> float:
	return get_viewport_rect().size.y / REF_H

func _draw_track() -> void:
	if road == null: return
	var pts := PackedVector2Array()
	for p in road.pos: pts.append(_map(Vector2(p.x, p.z)))
	if road.closed: pts.append(pts[0])
	var k := _k()
	_track.draw_polyline(pts, OUTLINE, (LINE_W + 2.0) * k, true)
	_track.draw_polyline(pts, LINE_COLOR, LINE_W * k, true)
	if road.closed:
		_mark(0, START_COLOR, "S/F")
	else:
		_mark(CarModel.START_NODE, START_COLOR, "Start")
		_mark(RaceEnd.finish_segment(road), FINISH_COLOR, "Finish")

## A short bar across the road at node `n` with a label.
func _mark(n: int, col: Color, text: String) -> void:
	n = road.node(n)
	var k := _k()
	var p := _map(Vector2(road.pos[n].x, road.pos[n].z))
	var rt := road.right[n]
	var d := (_map(Vector2(road.pos[n].x + rt.x, road.pos[n].z + rt.z)) - p).normalized() * 7.0 * k
	_track.draw_line(p - d, p + d, OUTLINE, 5.0 * k)
	_track.draw_line(p - d, p + d, col, 3.0 * k)
	_text(_track, p + Vector2(d.abs().x + 6.0 * k, -6.0 * k), text, col)

func _text(ci: CanvasItem, at: Vector2, s: String, col: Color) -> void:
	var f := ThemeDB.fallback_font; var fs := maxi(10, roundi(13.0 * _k()))
	ci.draw_string_outline(f, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, maxi(2, roundi(3.0 * _k())), Color.BLACK)
	ci.draw_string(f, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)

## Distance of a car along the road from node 0 (m).
func _s(c: CarModel) -> float:
	var n := road.node(c.segment)
	return _arc[n] + road.along(c.segment, c.pos)

func _draw() -> void:
	if road == null or not _track.visible or _arc.size() != road.count: return
	var k := _k()
	var player: CarModel = null
	for e: Dictionary in entries:
		if e.get("kind", "") == "player": player = e.car
	# nearest opponent ahead and behind the player along the road
	var ahead := {}; var behind := {}
	if player != null:
		var sp := _s(player)
		for e: Dictionary in entries:
			if e.get("kind", "") != "opponent": continue
			var g := _s(e.car) - sp
			if road.closed: g = wrapf(g, -_length * 0.5, _length * 0.5)
			if g >= 0.0 and (ahead.is_empty() or g < ahead.gap): ahead = {"e": e, "gap": g}
			if g < 0.0 and (behind.is_empty() or g > behind.gap): behind = {"e": e, "gap": g}
	for e: Dictionary in entries:          # player last: on top
		if e.get("kind", "") != "player": _dot(e, k, false)
	for e: Dictionary in entries:
		if e.get("kind", "") == "player": _dot(e, k, true)
	for a in [ahead, behind]:
		if a.is_empty(): continue
		var c: CarModel = a.e.car
		var p := _map(c.pos)
		_text(self, p + Vector2(10, 17) * k, "%+d m  %d km/h" % [roundi(a.gap), roundi(absf(c.v_long) * 3.6)],
				_colour(a.e))

func _dot(e: Dictionary, k: float, is_player: bool) -> void:
	var c: CarModel = e.car
	var p := _map(c.pos)
	var r := (PLAYER_R if is_player else DOT_R) * k
	draw_circle(p, r + 1.5 * k, OUTLINE)
	if is_player: draw_circle(p, r + 0.5 * k, Color.WHITE); r -= 1.5 * k
	draw_circle(p, r, _colour(e))

func _colour(e: Dictionary) -> Color:
	if e.has("colour"): return e.colour
	var c: CarModel = e.car
	if not _colours.has(c.car_name):
		_colours[c.car_name] = paint_colour(c.car_name, FALLBACK.get(e.get("kind", ""), Color.WHITE))
	return _colours[c.car_name]

## Dominant paint colour of `car` (see the header: an assumption, not the game's map colour), `fallback` without
## an exported model.
static func paint_colour(car: String, fallback: Color) -> Color:
	var path := ProjectSettings.globalize_path("%s/%s/%s.png" % [CarMesh.MODEL_DIR, car, PAINT_TEX])
	if not FileAccess.file_exists(path): return fallback
	var img := Image.load_from_file(path)
	if img == null or img.is_empty(): return fallback
	img.convert(Image.FORMAT_RGBA8)
	var cls: Image = null
	var mm: Dictionary = CarMesh.load_material_map(car).get("textures", {})
	if mm.has(PAINT_TEX): cls = CarMesh.class_image(mm[PAINT_TEX], img.get_size())
	var sum := Vector3.ZERO; var n := 0
	for y in img.get_height():
		for x in img.get_width():
			var px := img.get_pixel(x, y)
			if px.a < 0.5: continue
			if cls != null and roundi(cls.get_pixel(x, y).r * 255.0) != 0: continue    # 0 = paint
			sum += Vector3(px.r, px.g, px.b); n += 1
	if n == 0: return fallback
	sum /= n
	var col := Color(sum.x, sum.y, sum.z)
	return Color.from_hsv(col.h, col.s, maxf(col.v, PAINT_MIN_VALUE))
