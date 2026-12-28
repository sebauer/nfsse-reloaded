## Reloaded's debug track map (F4, on at startup, `--nodebugmap` hides it): the whole track over the 3D view, for
## balancing the AI. No background panel: the road is a light line with a dark outline, every racer a dot with a dark
## rim, so both stay readable on bright and dark scenery. Placed at the left: below the debug text block (F3,
## debug_overlay.gd; else below the game HUD's bar) and above the game HUD's tachometer (bottom left; the strip ends
## above it). Open roads: a tall strip down the left edge; circuits: a compact square. The track is turned to fit
## the space: open roads with the start straight below the finish (a line from bottom to top); circuits by the angle
## with the largest scale, in TURN_STEP steps, with the start / finish below the centre. Drawn once into a child canvas item; only
## the dots and labels are redrawn per frame, and nothing runs while the map is hidden.
## Cars: main.gd passes a list of entries, one per CarModel: {car: CarModel, kind: "player" / "opponent" /
## "traffic" / "police", colour: Color (optional), slot: int (an opponent's race slot, car k of the race; default 1)}. The opponent just ahead of and
## just behind the player in the race order (`race`, race_order.gd; without it the nearest along the road, circuits the
## shorter way round) get a label with the gap in metres (along the road, circuits plus whole laps), the speed in km/h and (in brackets) its difference to the player's,
## and below it the entry's optional `info` (String; main.gd: the opponent's AiDriver.rubber_short()).
##
## Colours: the game's map colours by race slot (GameHud.MAP_SLOT_COLOURS; hud.gd has the facts and the one
## assumption): player = slot 0 (red), opponent = its race slot (`slot`: car 1 ... 7 of a single race, default 1, yellow), police = slot 2, blinking as on the game's map
## between the slot-0 colour and palette index 252 (5 of 11 map draws in the slot-0 colour). An entry's own `colour` wins. Dots: slightly wider than the road line,
## with a dark rim; the player has a white ring instead of part of the rim (about the same size). Traffic (never on the
## game's map): small plain grey dots without a rim. Drawn from the bottom up: traffic, the other cars, the player.
class_name DebugMap
extends Control

const MARGIN := 8.0                 # from the window's left edge, the text block above and the tachometer below
const STRIP_WIDTH := 0.2            # open roads: the strip's width as a share of the window width
const CIRCUIT_SIZE := 0.34          # circuits: the square's side as a share of the window height
const TURN_STEP := 3                # degrees between the tried turns of the track (circuits)
const LINE_W := 2.0                 # px at 900 rows (all sizes scale with the window height / REF_H)
const REF_H := 900.0
const DOT_R := 2.0                  # dot radius (px at 900 rows): the line is LINE_W wide
const RIM := 1.0                    # dark rim around every dot
const PLAYER_RING := 1.0            # the player's white ring (replaces the dark rim's inner part)
const LINE_COLOR := Color(0.92, 0.92, 0.92)
const OUTLINE := Color(0, 0, 0, 0.75)
const START_COLOR := Color(0.3, 1.0, 0.3)
const FINISH_COLOR := Color(1.0, 0.3, 0.3)
const TRAFFIC_R := 2.0              # traffic: a plain dot of this radius (no rim) ...
const TRAFFIC_COLOR := Color(0.45, 0.45, 0.45)   # ... and colour

var debug_box: Control              # main.gd: the debug overlay (its bottom is the map's top while it is shown)
var hud: GameHud                    # main.gd: the game HUD (bar bottom, tachometer)
var road: TrackRoad
var entries: Array = []             # [{car, kind, colour?}], main.gd per frame while shown
var race: RaceOrder = null          # main.gd: the race's standings (ahead / behind in the race order)

var _arc := PackedFloat32Array()    # distance along the road from node 0 to node i (m)
var _length := 0.0                  # circuits: one lap (m); open roads: to the last node
var _track := Control.new()         # the cached track line
var _key := []                      # road and rect the cached line was built for
var _xf := Transform2D.IDENTITY     # world (x, z) -> map pixels
var _blink := 0                     # police: the game's map counter [0x4ba04], 0 .. 10 per draw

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
	# the same way up whatever the window's shape: open roads start straight below the finish, circuits try a full
	# turn and keep the start / finish below the track's centre
	var best := -1.0
	var p0 := Vector2(-road.pos[0].x, -road.pos[0].z)
	var fin := road.pos[RaceEnd.finish_segment(road)] if not road.closed else road.pos[0]
	var p1 := Vector2(-fin.x, -fin.z)
	# open roads: one turn only, the start straight below the finish (the road reads as a line from bottom to top)
	var turns: Array = []
	if road.closed:
		for deg in range(0, 360, TURN_STEP): turns.append(deg_to_rad(deg))
	else:
		var d := p1 - p0
		turns.append(-PI / 2.0 - atan2(d.y, d.x))
	for a: float in turns:
		var t := Transform2D(a, Vector2.ZERO)
		var lo := Vector2(INF, INF); var hi := -lo
		for p in road.pos:
			var q := t * Vector2(-p.x, -p.z)      # heading 0 = +z up, the road's right (-x) right: not mirrored
			lo = lo.min(q); hi = hi.max(q)
		if not road.closed and (t * p0).y <= (t * p1).y: continue
		if road.closed and (t * p0).y <= (lo.y + hi.y) * 0.5: continue
		var s := minf(r.size.x / maxf(hi.x - lo.x, 1.0), r.size.y / maxf(hi.y - lo.y, 1.0))
		if s > best:
			best = s
			var c := (lo + hi) * 0.5
			_xf = Transform2D(0.0, Vector2(s, s), 0.0, r.get_center() - c * s) * t

func _map(p: Vector2) -> Vector2:
	return _xf * Vector2(-p.x, -p.y)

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
	# the opponent just ahead of and just behind the player: in the race order (race_order.gd), else along the road
	var ahead := {}; var behind := {}
	var me: RaceOrder.Racer = race.racer(player) if race != null and player != null else null
	if me != null:
		var sp := _s(player)
		for e: Dictionary in entries:
			if e.get("kind", "") != "opponent": continue
			var r: RaceOrder.Racer = race.racer(e.car)
			if r == null or absi(r.place - me.place) != 1: continue
			var g := _s(e.car) - sp
			if road.closed:      # the road gap plus the whole laps between them (race progress)
				g = wrapf(g, -_length * 0.5, _length * 0.5)
				g += _length * roundf(((r.progress - me.progress) * _length / road.count - g) / _length)
			if r.place < me.place: ahead = {"e": e, "gap": g}
			else: behind = {"e": e, "gap": g}
	elif player != null:
		var sp := _s(player)
		for e: Dictionary in entries:
			if e.get("kind", "") != "opponent": continue
			var g := _s(e.car) - sp
			if road.closed: g = wrapf(g, -_length * 0.5, _length * 0.5)
			if g >= 0.0 and (ahead.is_empty() or g < ahead.gap): ahead = {"e": e, "gap": g}
			if g < 0.0 and (behind.is_empty() or g > behind.gap): behind = {"e": e, "gap": g}
	_blink = 0 if _blink >= 10 else _blink + 1
	for e: Dictionary in entries:          # traffic first: at the bottom
		if e.get("kind", "") == "traffic": draw_circle(_map(e.car.pos), TRAFFIC_R * k, TRAFFIC_COLOR)
	for e: Dictionary in entries:          # player last: on top
		if not e.get("kind", "") in ["player", "traffic"]: _dot(e, k, false)
	for e: Dictionary in entries:
		if e.get("kind", "") == "player": _dot(e, k, true)
	for a in [ahead, behind]:
		if a.is_empty(): continue
		var c: CarModel = a.e.car
		var p := _map(c.pos)
		var t := "%+d m  %d km/h" % [roundi(a.gap), roundi(absf(c.v_long) * 3.6)]
		if player != null: t += " (%+d)" % roundi((absf(c.v_long) - absf(player.v_long)) * 3.6)   # vs the player's speed
		_text(self, p + Vector2(10, 17) * k, t, _colour(a.e))
		var info: String = a.e.get("info", "")
		if info != "": _text(self, p + Vector2(10, 33) * k, info, _colour(a.e))

func _dot(e: Dictionary, k: float, is_player: bool) -> void:
	var c: CarModel = e.car
	var p := _map(c.pos)
	var r := DOT_R * k
	draw_circle(p, r + (PLAYER_RING + RIM) * k if is_player else r + RIM * k, OUTLINE)
	if is_player: draw_circle(p, r + PLAYER_RING * k, Color.WHITE)
	draw_circle(p, r, _colour(e))

func _colour(e: Dictionary) -> Color:
	if e.has("colour"): return e.colour
	var sc: Array = GameHud.MAP_SLOT_COLOURS
	match e.get("kind", ""):
		"player": return sc[0]
		"opponent": return sc[int(e.get("slot", 1)) % sc.size()]
		"police": return sc[0] if _blink > 5 else GameHud.MAP_INDEX_252
	return Color.WHITE
