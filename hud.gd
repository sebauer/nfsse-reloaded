## The game's race HUD drawn over the 3D view: the 32-row bar at the top (all views), the R&T tachometer
## (bottom left) and the map (bottom right) in the views outside the cockpit. Fed from the ported state
## (CarModel, TrackRoad) and a race clock of its own.
## How the EXE does it (static reading, not compared in game; toolkit/docs/EXE.md has no HUD section yet):
## - bar 'stat' and its labels: full redraw 0x2f2a4; values: 0x30d8c (640x480 branch, [0x4c308] != 0), which
##   calls the digit painters 0x2d5dc (clock), 0x2ddc0 (speed), 0x2dee8 (gear), 0x2df78 (miles), 0x2e100 (laps),
##   0x2e368 (position). Fonts from the shape names in data 0xf6c84 (grey 'gry0'..'gryb' -> [0x656b8], yellow
##   'yel0'..'yelb' -> [0x656e8], red 'red0'..'redb' -> [0x65728]), loaded at 0x5f574.
## - tachometer: 0x31168 (exterior HUD 0x314e4 only), needle from 0x5f382 / 0x311b6.
## - map: 0x31cb4 (board 'mpbd' outside the cockpit view, road lines 0x32074).
##
## The art comes from the game's HUD archive, exported with
## `python3 toolkit/nfsse/maskhi.py <game>/SIMDATA/MISC/MASKHI.FSH cars/hud` (EA data, ignored by git):
## res://cars/hud/hud.json plus one PNG per shape, positions on the 640x480 screen.
##
## Layout: the 640x480 positions scaled like the cockpit art (as large as the window allows, centred
## vertically); on a window wider than 4:3 the bar's groups, the tachometer and the map are spread over the
## width the way the Enhanced patch spreads them (patcher nfsse/hud.py, 1024x768 reference layout).
## Tachometer and map are scaled by `element_scale` (Reloaded option "HUD scale", default 0.65; 1.0 = the game's
## size) about their outer bottom corner (tachometer: bottom left, map: bottom right), so they keep their place at
## the window's edges; the bar and the start lights keep their size.
## Race simulation on (`start` enabled, race_start.gd): the clock is the game's race clock ([0x65c94] - 300,
## 0x2d3ac), the start lights (0x2dbbc) replace the bar while the clock is under 360, the yellow time appears
## at clock 390 (0x2d5e5). Off: the clock counts the simulated time since the reset and the bar shows at once.
## Keys: F3 = Reloaded's debug overlay (cycles off / text + FPS line / + frame-time graph; text + FPS line at startup,
## placed below the bar), F8 = this HUD on/off (the game's HUD key; its HUD modes are not ported yet).
class_name GameHud
extends Control

const HUD_DIR := "res://cars/hud"
const ART_SIZE := Vector2(640, 480)
const ART_FILTER := CanvasItem.TEXTURE_FILTER_LINEAR
const BAR_ROWS := 32.0           # the bar 'stat' and the start-light strip over it (640x480 rows)
## Column groups of the bar (patcher hud.py regroup of 'stat') and their shift at the patch's 1024x768
## layout (D = 384 extra columns); Reloaded scales the shifts by D / 384 for any window width.
const GROUP_CUTS := [0, 113, 258, 349, 405, 542, 640]
const GROUP_SHIFT := [0.0, 16.0, 192.0, 352.0, 368.0, 384.0]
const GROUP_REF_D := 384.0
## Digit positions on the 640x480 screen (0x30d8c, 640x480 branch) and the bar's group they move with:
const CLOCK_YEL := [144, 5, 19, 8, 1]     # x, y, digit step, gap after mm and ss, group (0x2d5dc)
const CLOCK_GRY := [31, 8, 13, 7, 0]      # reference time (0x2f2a4 -> 0x2d6b4)
const SPEED_AT := [262, 2, 27, 2]         # x, y, step, group: red digits, 3 of them (0x2ddc0)
const GEAR_AT := [378, 5, 3]              # x, y, group (0x2dee8)
const MILES_AT := [440, 5, 19, 7, 4]      # x, y, step, gap, group (0x2df78)
const LAPS_AT := [448, 5, 19, 498, 4]     # x, y, step, x of the total, group (0x2e100)
const POS_AT := [580, 5, 5]               # x, y, group (0x2e368)
const MPH_PER_MPS := 0x23d70 / 65536.0    # 2.24 (0x2de09); the metric switch [0x7d140] is not ported
## The game's clock [0x65c94] runs at 60 Hz; the bar shows mm:ss.t (0x2d3ac: t = ticks % 60 / 6).
const CLOCK_HZ := 60
## Remaining distance in tenths of a mile per segment: 3 × 16 / 1600 (0x2dfd4); km: / 1000.
const MILES_NUM := 48
const MILES_DEN := 1600
## Tachometer (0x5f382, 0x311b6): needle angle 425 + 600 × rpm / redline in 1/1024 circle (x by cos, y by
## sin, screen y down: 0 rpm lower left, clockwise), rpm clamped to redline + 980 (PBS 0x0ac); tip at 3/4 of
## the half size of 'tach' from its centre, the needle from the tip to a quarter of the way to the centre,
## three 1-pixel lines (+0, +x, +y), colour = palette nearest to VGA (63, 0, 0) (0x55abf).
const TACH_A0 := 425
const TACH_SPAN := 600
const TACH_OVER := 980
const NEEDLE_COLOR := Color(1, 0, 0)
## Map (0x31cb4): heading-up around the node of the car's segment (node angle +0x16), 1 pixel per 8 track
## units (positions >> 19), every 16th node joined by white lines (colour [0x5d5c4] = VGA (63, 63, 63)).
## Centre in the board: the map buffer origin is 2 and the lines are centred at (+0x38, +0x45); the board is
## drawn at (2, 2) of the buffer. Where the buffer lands on screen is not traced: Reloaded puts the board at
## its own position (510, 303). The car is drawn as 'pos1'; opponents, police and the arrows ('aro1',
## 'aru1') for cars off the map do not exist in Reloaded.
const MAP_CENTRE := Vector2(56, 69)
const MAP_UNITS_PER_PX := 8.0
const MAP_NODE_STEP := 16
const MAP_LINE_COLOR := Color(1, 1, 1)
## Not available in Reloaded, shown as assumed values: total laps of a circuit race (the race setup,
## [0x5c160]) and the race position (always 1 of 2, label 'head' "/2").
const TOTAL_LAPS := 2
const RACE_POSITION := 1
## Scale of the tachometer and the map (Reloaded, not in the game): 1.0 = the game's size and layout.
const ELEMENT_SCALE_DEFAULT := 0.65
const ELEMENT_SCALE_MIN := 0.4
const ELEMENT_SCALE_MAX := 1.0

var info := {}                 # shape name -> {x, y, w, h}
var tex := {}                  # shape name -> ImageTexture
var _cols := {}                # "shape:column" -> 1-pixel-wide ImageTexture (gap fill of _grouped)
var hint := ""                 # why there is no HUD (status line), "" = fine
var car: CarModel
var road: TrackRoad
var exterior := true           # tachometer and map: every view except the cockpit (mode 0)
var debug_label: DebugOverlay  # Reloaded's debug overlay (main.gd), cycled with F3, kept below the bar
var clock := 0.0               # race time in seconds: the race clock - 300 with the race simulation, else since
							   # the last reset
var start: RaceStart           # main.gd's race start (race clock, start lights); null or disabled = own clock
var lap := 1                   # circuits: current lap (car +0x50), counted here from the segment wrap
var lap_start := 0.0           # clock at the start of the current lap
var best_lap := -1.0           # circuits: best lap time of this run (grey clock), -1 = none yet
var _last_seg := -1
var _fresh := true             # first update after a reset
var _lap_valid := false        # the current lap began at the line or at the race start (else no best lap)
var _map: Control              # child with clip_contents: the map's board and lines
## Tachometer and map size (main.gd's "HUD scale" slider); the bar and the start lights are not scaled.
var element_scale := ELEMENT_SCALE_DEFAULT :
	set(v): element_scale = clampf(v, ELEMENT_SCALE_MIN, ELEMENT_SCALE_MAX); queue_redraw()

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = ART_FILTER
	_map = Control.new(); _map.clip_contents = true; _map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_map)
	_map.draw.connect(_draw_map)
	hint = load_art()

## Loads the exported HUD archive. Returns "" or the reason why there is none.
func load_art() -> String:
	info = {}; tex.clear(); _cols.clear()
	var path := HUD_DIR + "/hud.json"
	if not FileAccess.file_exists(path):
		return "No game HUD (%s missing):\npython3 toolkit/nfsse/maskhi.py <game>/SIMDATA/MISC/MASKHI.FSH cars/hud" % \
				ProjectSettings.globalize_path(path)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY: return "Cannot read HUD JSON: " + path
	var shapes: Dictionary = (data as Dictionary).get("shapes", {})
	for n in shapes:
		var s: Dictionary = shapes[n]
		var img := Image.load_from_file(ProjectSettings.globalize_path("%s/%s" % [HUD_DIR, str(s.get("file", ""))]))
		if img == null or img.is_empty(): return "HUD image missing: " + str(s.get("file", ""))
		img.fix_alpha_edges()
		tex[n] = ImageTexture.create_from_image(img)
	info = shapes
	return ""

func loaded() -> bool:
	return not info.is_empty()

## Back to the start (car reset, track change): the clock and the lap count start again.
func reset() -> void:
	clock = 0.0; lap = 1; lap_start = 0.0; best_lap = -1.0; _last_seg = -1; _fresh = true

## Per drawn frame from main.gd: the clock runs with the simulated time.
func step(dt: float, c: CarModel, r: TrackRoad, outside: bool) -> void:
	car = c; road = r; exterior = outside
	if start != null and start.enabled: clock = start.race_time()
	else: clock += dt
	if road != null and road.closed:
		var s := car.segment
		if _fresh: _lap_valid = s <= CarModel.START_NODE + 1    # reset to the start; --seg starts mid-lap
		# a lap: the segment wraps from the last quarter of the circuit into the first one
		if _last_seg >= 0 and _last_seg > road.count * 0.75 and s < road.count * 0.25:
			var t := clock - lap_start
			if _lap_valid and (best_lap < 0.0 or t < best_lap): best_lap = t
			lap += 1; lap_start = clock; _lap_valid = true
		_last_seg = s
	_fresh = false
	if debug_label != null: debug_label.top = bar_bottom()
	if visible:
		queue_redraw(); _map.queue_redraw()

func _input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo: return
	if k.physical_keycode == KEY_F3 and debug_label != null: debug_label.cycle()
	if k.physical_keycode == KEY_F8: visible = not visible

## Screen y of the bar's bottom edge (start lights included), 0 when the HUD is hidden or has no art.
func bar_bottom() -> float:
	if not visible or not loaded(): return 0.0
	var f := _frame()
	return ceilf((f[1] as Vector2).y + BAR_ROWS * float(f[0]))

## The 640x480 frame: scale k, its top-left corner, and D = the extra width beyond 4:3 in 640x480 pixels.
func _frame() -> Array:
	var w := get_viewport_rect().size
	var k := minf(w.x / ART_SIZE.x, w.y / ART_SIZE.y)
	return [k, Vector2(0.0, (w.y - ART_SIZE.y * k) * 0.5), maxf(w.x / k - ART_SIZE.x, 0.0)]

var _shift: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]

func _draw() -> void:
	if not loaded() or car == null:
		_map.visible = false; return
	var f := _frame(); var k: float = f[0]; var o: Vector2 = f[1]; var d: float = f[2]
	for g in 6: _shift[g] = GROUP_SHIFT[g] * d / GROUP_REF_D
	draw_set_transform(o, 0.0, Vector2(k, k))
	if start != null and start.lights_shown(): _lights(d)
	else: _bar()
	var es := element_scale
	if exterior and tex.has("tach"):
		var ts: Dictionary = info["tach"]
		var tp := Vector2(float(ts["x"]), float(ts["y"]) + float(ts["h"]))      # pivot: bottom left
		draw_set_transform(o + tp * (1.0 - es) * k, 0.0, Vector2(k, k) * es)
		_tach()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_map.visible = exterior and road != null and tex.has("mpbd")
	if _map.visible:
		var mb: Dictionary = info["mpbd"]
		var mp := Vector2(float(mb["x"]) + _shift[5], float(mb["y"]))
		var ms := Vector2(float(mb["w"]), float(mb["h"]))
		var pv := mp + ms                                                      # pivot: bottom right
		_map.position = o + (pv * (1.0 - es) + mp * es) * k
		_map.size = ms * k * es

# --- the bar ---

func _bar() -> void:
	_grouped("stat")
	_grouped("segt")                  # the game's label for the left half in a normal race ([0x4b8cc] = 0)
	var circuit := road != null and road.closed
	var label := "lap#" if circuit else "mile"
	_at(label, _shift[4]); _at("head", _shift[5])
	# reference time (grey): circuits [0x5c20c] (Reloaded: the best lap of this run), open roads the record
	# of the track section from the records table [0x76ce4] (not in Reloaded: left blank)
	if circuit and best_lap >= 0.0: _clock("gry", best_lap, CLOCK_GRY)
	# race time (yellow): open roads the race clock, circuits the time of the current lap (0x30da8)
	if start == null or not start.enabled or start.clock >= RaceStart.CLOCK_DIGITS:
		_clock("yel", clock - lap_start if circuit else clock, CLOCK_YEL)
	_speed()
	var gx := float(GEAR_AT[0]) + _shift[GEAR_AT[2]]
	_glyph("yelr" if car.gear == -2 else ("yeln" if car.gear == -1 else "yel%d" % clampi(car.gear + 1, 0, 9)),
			gx, GEAR_AT[1])
	if circuit: _laps()
	else: _miles()
	_glyph("yel%d" % RACE_POSITION, float(POS_AT[0]) + _shift[POS_AT[2]], POS_AT[1])

## Start lights (0x2dbbc, 640x480 branch): a black strip over the bar's 32 rows (fill [0x5d5c8]), five lamps at
## x = 130 i, y = 1. On a window wider than 4:3 the lamps and their step are stretched by the width like the
## Enhanced patch does (hud.py keeps 3 columns at each edge and stretches the middle; exe.py scales the step).
func _lights(d: float) -> void:
	var sx := (ART_SIZE.x + d) / ART_SIZE.x
	draw_rect(Rect2(0.0, 0.0, ART_SIZE.x + d, 32.0), Color.BLACK)
	var step := roundf(RaceStart.LAMP_X_STEP * sx)
	for i in RaceStart.LAMPS:
		var n := start.lamp(i)
		if not tex.has(n): continue
		var t: Texture2D = tex[n]
		var w := float(t.get_width()); var h := float(t.get_height()); var nw := roundf(w * sx)
		var x := step * i; var y := RaceStart.LAMP_Y
		draw_texture_rect_region(t, Rect2(x, y, 3.0, h), Rect2(0.0, 0.0, 3.0, h))
		draw_texture_rect_region(t, Rect2(x + 3.0, y, nw - 6.0, h), Rect2(3.0, 0.0, w - 6.0, h))
		draw_texture_rect_region(t, Rect2(x + nw - 3.0, y, 3.0, h), Rect2(w - 3.0, 0.0, 3.0, h))

## A shape at its own position, split at the bar's group cuts; the gaps the shift opens repeat the last
## column before them (the patcher's regroup).
func _grouped(n: String) -> void:
	if not tex.has(n): return
	var s: Dictionary = info[n]
	var t: Texture2D = tex[n]
	var x0 := float(s["x"]); var y0 := float(s["y"]); var w := float(s["w"]); var h := float(s["h"])
	for g in 6:
		var a := maxf(float(GROUP_CUTS[g]), x0); var b := minf(float(GROUP_CUTS[g + 1]), x0 + w)
		if b <= a: continue
		draw_texture_rect_region(t, Rect2(a + _shift[g], y0, b - a, h), Rect2(a - x0, 0, b - a, h))
		var gap: float = _shift[g + 1] - _shift[g] if g < 5 else 0.0
		if gap > 0.0 and b < x0 + w:
			draw_texture_rect(_column(n, int(b - 1.0 - x0)), Rect2(b + _shift[g], y0, gap, h), false)

## One column of a shape as its own texture: stretched over a gap, a region of the full texture would pick up
## the next column through the linear filter (the gear box's yellow edge turned the speed gap brown).
func _column(n: String, c: int) -> Texture2D:
	var key := "%s:%d" % [n, c]
	if not _cols.has(key):
		var img := (tex[n] as Texture2D).get_image()
		_cols[key] = ImageTexture.create_from_image(img.get_region(Rect2i(c, 0, 1, img.get_height())))
	return _cols[key]

## A shape at its own position, moved right by `dx`.
func _at(n: String, dx: float) -> void:
	if not tex.has(n): return
	var s: Dictionary = info[n]
	draw_texture(tex[n], Vector2(float(s["x"]) + dx, float(s["y"])))

## A digit shape with its top-left corner at (x, y) (0x81214 draws at the given point).
func _glyph(n: String, x: float, y: float) -> void:
	if tex.has(n): draw_texture(tex[n], Vector2(x, y))

## `count` digits of v (the lowest ones, leading zeros drawn: 0x2d47c) from x to the right.
func _digits(font: String, v: int, count: int, x: float, y: float, step: float) -> void:
	for i in range(count - 1, -1, -1):
		_glyph("%s%d" % [font, v % 10], x + step * i, y)
		@warning_ignore("integer_division")
		v = v / 10

## mm:ss.t as 0x2d5dc / 0x2d6b4 draw it: minutes 2 digits, gap, seconds 2 digits, gap, tenths.
func _clock(font: String, seconds: float, at: Array) -> void:
	var t := maxi(int(seconds * CLOCK_HZ), 0)
	@warning_ignore("integer_division")
	var mm := t / 3600
	@warning_ignore("integer_division")
	var ss := (t % 3600) / 60
	@warning_ignore("integer_division")
	var tt := (t % 60) / 6
	var step := float(at[2]); var gap := float(at[3])
	var x := float(at[0]) + _shift[at[4]]; var y := float(at[1])
	_digits(font, mm, 2, x, y, step)
	x += 2.0 * step + gap; _digits(font, ss, 2, x, y, step)
	x += 2.0 * step + gap; _digits(font, tt, 1, x, y, step)

## Speed in mph, three red digits, leading zeros blank except the last (0x2ddc0).
func _speed() -> void:
	var v := int(absf(car.v_long) * MPH_PER_MPS)
	var x := float(SPEED_AT[0]) + _shift[SPEED_AT[3]]
	var lead := true
	@warning_ignore("integer_division")
	var dig := [v / 100 % 10, v / 10 % 10, v % 10]
	for i in 3:
		var dv: int = dig[i]
		if dv == 0 and i < 2 and lead: _glyph("redb", x, SPEED_AT[1])
		else: _glyph("red%d" % dv, x, SPEED_AT[1]); lead = false
		x += float(SPEED_AT[2])

## Open roads: remaining distance in tenths of a mile, one digit, the bar's '.', one digit (0x2df78).
## Counted to the finish line [0x5c164] (race_end.gd), not to the end of the road data.
func _miles() -> void:
	var left := 0
	if road != null:
		var fin := RaceEnd.finish_segment(road)
		@warning_ignore("integer_division")
		left = (fin - car.segment) * MILES_NUM / MILES_DEN + 1 if fin > car.segment else 0
	var x := float(MILES_AT[0]) + _shift[MILES_AT[4]]
	@warning_ignore("integer_division")
	_glyph("yel%d" % mini(left / 10, 9), x, MILES_AT[1])
	_glyph("yel%d" % (left % 10), x + float(MILES_AT[2] + MILES_AT[3]), MILES_AT[1])

## Circuits: lap, the label's '/', total laps (0x2e100); one digit right-aligned, two from x.
func _laps() -> void:
	var dx := _shift[LAPS_AT[4]]; var x := float(LAPS_AT[0]) + dx; var y := float(LAPS_AT[1])
	var step := float(LAPS_AT[2])
	var l := mini(lap, TOTAL_LAPS)
	if l >= 10: _digits("yel", l, 2, x, y, step)
	else: _glyph("yelb", x, y); _digits("yel", l, 1, x + step, y, step)
	_digits("yel", TOTAL_LAPS, 2 if TOTAL_LAPS >= 10 else 1, float(LAPS_AT[3]) + dx, y, step)

# --- tachometer (exterior views) ---

func _tach() -> void:
	if not tex.has("tach"): return
	var s: Dictionary = info["tach"]
	var x := float(s["x"]); var y := float(s["y"])
	draw_texture(tex["tach"], Vector2(x, y))
	@warning_ignore("integer_division")
	var c := Vector2i(int(s["w"]) / 2 + int(s["x"]), int(s["h"]) / 2 + int(s["y"]))
	@warning_ignore("integer_division")
	var hw := int(s["w"]) / 2
	@warning_ignore("integer_division")
	var r := hw - hw / 4                                  # 3/4 of the half width (0x5f3cf)
	var red := maxi(int(car.p.get("redline", 6000.0)), 1)
	var rpm := mini(car.rpm, red + TACH_OVER)
	@warning_ignore("integer_division")
	var a := TACH_A0 + rpm * TACH_SPAN / red
	var th := float(a) * TAU / 1024.0
	var tip := c + Vector2i(roundi(r * cos(th)), roundi(r * sin(th)))
	@warning_ignore("integer_division")
	var mid := (c + tip) / 2
	@warning_ignore("integer_division")
	var q := (c + mid) / 2
	for off in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1)]:
		draw_line(Vector2(tip) + off + Vector2(0.5, 0.5), Vector2(q) + off + Vector2(0.5, 0.5), NEEDLE_COLOR, 1.0)

# --- map (exterior views), drawn by the clipping child _map ---

func _draw_map() -> void:
	if road == null or car == null or not tex.has("mpbd"): return
	var k: float = _frame()[0] * element_scale
	_map.draw_set_transform(Vector2.ZERO, 0.0, Vector2(k, k))
	_map.draw_texture(tex["mpbd"], Vector2.ZERO)
	var seg := road.node(car.segment)
	var n0 := road.pos[seg]; var h := road.heading[seg]
	var fwd := Vector2(sin(h), cos(h)); var rgt := Vector2(-cos(h), sin(h))   # Reloaded (x, z)
	var to_map := func(p: Vector2) -> Vector2:
		var dp := p - Vector2(n0.x, n0.z)
		return MAP_CENTRE + Vector2(dp.dot(rgt), -dp.dot(fwd)) / MAP_UNITS_PER_PX
	var pts := PackedVector2Array()
	var i := posmod(seg, MAP_NODE_STEP)
	while i < road.count:
		pts.append(to_map.call(Vector2(road.pos[i].x, road.pos[i].z)))
		i += MAP_NODE_STEP
	if road.closed and pts.size() > 2: pts.append(pts[0])
	if pts.size() >= 2: _map.draw_polyline(pts, MAP_LINE_COLOR, 1.0)
	if tex.has("pos1"):
		var cp: Vector2 = to_map.call(car.pos)
		var ps: Dictionary = info["pos1"]
		@warning_ignore("integer_division")
		_map.draw_texture(tex["pos1"], (cp - Vector2(int(ps["w"]) / 2, int(ps["h"]) / 2)).floor())
	_map.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
