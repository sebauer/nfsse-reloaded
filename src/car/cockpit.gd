## The game's cockpit view (camera mode 0) drawn over the 3D view: dashboard, steering wheel frames, needles,
## digital speedometer, gear lever animation, radar detector lights and the rear-view mirror.
## How the EXE does it: toolkit/docs/EXE.md "Cockpit view" (static reading of the code, not compared in game).
##
## The art comes from the game's cockpit archives, exported with
## `python3 toolkit/nfsse/dash.py export <game>/SIMDATA/DASH gamedata/cars/dash` (EA data, ignored by git):
## res://gamedata/cars/dash/<CAR>/<CAR>.json plus one PNG per shape, all positions in 640x480 screen pixels.
## The PNGs are read directly (Image.load_from_file), so they need no import by the editor.
##
## The 640x480 picture is drawn at 4:3, centred and as large as the window allows; the strips beside it
## (or above and below it) get BORDER_COLOR. The 3D view behind it uses the whole window.
## Side art (Reloaded only, own drawings, per car): assets/cockpit_sides/<CAR>/ continues the picture to the left and
## right of the 640 columns on a wider window (_load_sides, sides_shown).
class_name Cockpit
extends Control

const DASH_DIR := GamePaths.CARS + "/dash"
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
## Side art (Reloaded): on by default for a car that has it (--cockpitsides=off, panel "Cockpit side art").
static var sides_on := true
var wide_tex: Texture2D        # left part + dash + right part in one texture, so the joins filter like any other texel; null = none
var side_w := 0.0              # width of each part (art pixels)
var side_mirror := Rect2()     # the completed interior mirror (art pixels)
var side_gear := Rect2()       # sides.json "gear": the framed field inside the gate picture (art pixels), empty = none
var door := {}                 # sides.json "door_mirror" ({} = none): glass rect and outline, its camera's eye, yaw, pitch, fov
var door_texture: Texture2D    # the picture in the door mirror's glass (a SubViewport of main.gd)
var _door_uv := PackedVector2Array()       # the glass outline in the picture, left and right swapped
var _door_outline := PackedVector2Array()  # the glass outline (art pixels)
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

## ---- Cockpit light (Reloaded only, docs/LIGHTING.md 1.9; the game draws the dashboard at full brightness always) ----
## The dashboard art is painted in daylight. Reloaded MEASURES the light the dashboard gets and multiplies the art with
## it per frame (update_light): a light probe in the 3D scene, two small matte white quads just in front of and below
## the driver's eye, tilted like a dashboard (PROBE_*), rendered every frame by a tiny SubViewport (probe_vp, own
## Camera3D that sees only the probe layers, own neutral Environment: the scene's ambient, no tonemapping / glow / fog,
## HDR linear output). What the quads show is real Godot lighting at that spot: the sun with its shadow map (trees,
## buildings, bridges, tunnel roofs, other cars; not the own car, whose body is hidden in the cockpit view), the
## ambient (with the tunnel darkness), the pool lights of track_lights.gd and the car lights.
## Quad "all" (PROBE_ALL_LAYER) takes every light; quad "sun" (PROBE_SUN_LAYER) is excluded from the pool and car
## lights' light_cull_mask (track_lights.gd, car_lights.gd), so it takes the sun and the ambient only: lamps = all - sun.
## Normalised to the daylight reference (probe_ref: the same quad, unshadowed, under the track's STANDARD variant light
## at default sliders, for the current probe normal), capped at 1: never brighter than the painted bitmap.
## The needles are backlit: they dim only COCKPIT_INSTR_DIM of the way and keep no tint. The mirror is not touched.
## Without a measurement (--headless / dummy renderer, the first frames after the probe was switched on) the light
## falls back to probe_ref of the current scene light: the same quad without shadows and lamps.
## The measured light f (per channel, 0 ... 1) is compressed before it reaches the art: dash = 1 - range × (1 - f)
## (lerp(1, f, range)), so the swing shrinks to `range` of the measured one and the tint with it: range 0.45 keeps a
## tunnel (f ~0.3) at ~0.69 and total darkness at 0.55, open sun stays exactly 1 (the painted art). The full measured
## swing (range 1) looked far too wide in the game (Sebastian, CY1 / CY2, 2026-12-10).
## Panel "Cockpit light" (strength, 0 = exactly the old picture, probe off), "Cockpit light range" (range_k, the
## compression above) and "Cockpit lamp light" (× the lamps' share).
## All values are Reloaded guesses (untuned), none from the EXE.
## Default factor of a dark scene (LIGHT_SCENE "dark": every T variant, TR3, TR4, TR7) on the sun / ambient part of the
## light; a LIGHT_SCENE "cockpit" field replaces it (TR3, TR4, TR7: their night scenes are lit by a day sun). The lamps
## are not scaled by it. A scene mood knob, not light transport: the measurement cannot know that TR4's sun is "night".
const COCKPIT_DARK := 0.75
## Share of the light colour's hue kept (0 = grey light, 1 = the full sun / ambient / lamp colour). The range
## compression scales the remaining tint by range_k again (0.6 × 0.45: ~27 % of the hue at the default).
const COCKPIT_TINT := 0.6
## The backlit needles dim this part of the way the dashboard dims (0 = never, 1 = like the dashboard).
const COCKPIT_INSTR_DIM := 0.15
const COCKPIT_LAMP_MAX := 2.0   # "Cockpit lamp light" slider maximum
## Probe: render layers (20 and 19 are CarMesh.CAR_LAYER and CarLights.HEAD_SHADOW_LAYER). Every other camera
## (main view, mirror, the car's reflection probe) leaves PROBE_LAYERS out of its cull mask.
const PROBE_ALL_LAYER := 1 << 17    # render layer 18: lit by every light
const PROBE_SUN_LAYER := 1 << 16    # render layer 17: lit by the sun (and the ambient) only
const PROBE_LAYERS := PROBE_ALL_LAYER | PROBE_SUN_LAYER
## Probe place in the camera's frame (m; x right, y up, z forward): ahead of and below the eye, about where the top of
## the dashboard is. Its normal is the camera's up tilted PROBE_TILT_DEG back towards the driver (a dashboard faces the
## driver and the sky): a sun behind the car lights it more, one ahead less (normalised away in daylight, probe_ref).
const PROBE_POS := Vector3(0.0, -0.25, 0.45)
const PROBE_TILT_DEG := 20.0
const PROBE_QUAD := 0.1             # edge of each quad (m); side by side: "all" on the left, "sun" on the right
## Probe viewport (each quad 16 x 16 pixels). Not smaller: at 16 x 8 Godot's clustered light assignment (Forward+)
## lost single pool lights in some frames (dropouts of up to 60 % of the lamp light, 2026-12-10); from 32 x 16 on the
## lamp part matches the omni formula (verify/cockpit_light.gd "pool") within the 2-frame read lag.
const PROBE_PX := Vector2i(32, 16)
const PROBE_SAMPLES := 4            # per quad a grid of 4 x 4 pixels is averaged (inside its border)
## Low-pass of the measured light (time constant, s; 0 = off, the default): the measurement is clean (sun part within
## ±0.5 % frame to frame in open sun, the lamp part follows Godot's omni formula), so a shadow edge or a tunnel portal
## reaches the dashboard 2 frames (probe_lag: the async read) after the probe saw it, at once. Raise it (e.g. 0.02) only if something
## flickers frame by frame.
const PROBE_TAU := 0.0

static var light_strength := 1.0   # "Cockpit light" (--cockpitlight=<k>, 0 ... 1; 0 = the unlit picture of before)
static var lamp_k := 1.0           # "Cockpit lamp light" (--cockpitlamps=<k>, 0 ... COCKPIT_LAMP_MAX)
## "Cockpit light range" (--cockpitrange=<k>, 0 ... 1): share of the measured swing the dashboard follows
## (0 = always the original art, 1 = the full measured light)
const COCKPIT_RANGE := 0.45
static var range_k := COCKPIT_RANGE
static var light_label: Label      # "Cockpit light" label: shows the current factor
var dash_mod := Color.WHITE        # modulate of the dashboard, wheel, gauge faces, digits, radar, gear lever (update_light)
var instr_mod := Color.WHITE       # modulate of the needles only (backlit)
var light_now := Color.WHITE       # the full light colour before the range and the strength (label, verify)
var light_dash := Color.WHITE      # light_now compressed by range_k (= dash_mod at "Cockpit light" 1; label, verify)
var probe_sun := Color.BLACK       # last measurement / ref: the "sun" quad (sun + ambient) (verify)
var probe_lamps := Color.BLACK     # last measurement / ref: "all" - "sun" (pool and car lights) (verify)
var probe_read_us := 0            # time the last get_image of the probe took (µs, verify; Compatibility only)
var probe_ok := false              # the last update_light used a measurement (false: fallback probe_ref)
var probe_vp: SubViewport          # the probe's viewport (build_probe)
var probe_cam: Camera3D
var probe_root: Node3D             # the two quads; its +z is the probe normal
var probe_env: Environment         # the probe camera's environment (ambient copied from the scene's every frame)
static var probe_every := 1        # render the probe every n-th frame (--cockpitprobe=<n>; 0 = probe off: fallback)
var _probe_frames := 0             # frames the probe viewport has rendered since it was switched on
var _probe_n := 0
var _probe_due := false            # the probe renders this frame: the next update_light reads it
var _rd: RenderingDevice            # the main RenderingDevice (null: Compatibility renderer, get_image instead)
var _probe_gen := 0                # bumped when the probe is switched off: older async results are dropped
var _probe_pending := 0            # async reads on their way
var probe_lag := 0                 # frames from the probe's render to its data (verify)
var _meas_ok := false              # _meas_sun / _meas_lamp hold a measurement
var _meas_sun := Color.BLACK       # last measured "sun" quad (linear, unnormalised)
var _meas_lamp := Color.BLACK      # last measured "all" - "sun"
var _light_snap := true            # next update_light takes the values at once (car / track loaded)
static var _label_lum := -1.0   # the label's last shown light (static: the label is)

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = ART_FILTER
	# no probe without a renderer (--headless: the dummy renderer has no textures to read): fallback only
	if DisplayServer.get_name() != "headless": _build_probe()

## Loads the cockpit of a car (PBS name, e.g. DVIPER). Returns "" or the reason why there is none.
func load_car(c: CarModel, name: String) -> String:
	car = c; car_name = name.trim_suffix("_tuned")
	info = {}; tex.clear(); hint = ""; wide_tex = null; door = {}
	_gear_now = car.gear; _gear_from = car.gear
	_light_snap = true
	var path := "%s/%s/%s.json" % [DASH_DIR, car_name, car_name]
	if not FileAccess.file_exists(path):
		hint = "No cockpit for %s (%s missing):\npython3 toolkit/nfsse/dash.py export <game>/SIMDATA/DASH gamedata/cars/dash" % [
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
	_load_sides()
	queue_redraw()
	return ""

## The side art of the car, if there is any: <CAR>/sides.json {width, height, left, right, mirror.rect, door_mirror}
## and its two PNGs, `width` x 480 each, imported as Image (the PNG's own pixels, no mipmaps, not on the GPU). Joined
## with the dash picture in memory only (wide_tex).
func _load_sides() -> void:
	var dir := "%s/%s" % [GamePaths.COCKPIT_SIDES, car_name]
	if not FileAccess.file_exists(dir + "/sides.json"): return
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir + "/sides.json"))
	if typeof(d) != TYPE_DICTIONARY: push_warning("Cannot read " + dir + "/sides.json"); return
	var w := int(d["width"]); var h := int(ART_SIZE.y)
	var parts: Array[Image] = []
	var dash := "%s/%s/%s" % [DASH_DIR, car_name, info["shapes"]["dash"]["file"]]
	for p: String in [dir + "/" + str(d["left"]), dash, dir + "/" + str(d["right"])]:
		var img: Image = null
		if p == dash: img = Image.load_from_file(ProjectSettings.globalize_path(p))
		elif ResourceLoader.exists(p): img = (load(p) as Image).duplicate()
		if img == null or img.get_size() != Vector2i(int(ART_SIZE.x) if p == dash else w, h):
			push_warning("Cockpit side art: missing or wrong size: " + p); return
		img.convert(Image.FORMAT_RGBA8); parts.append(img)
	var all := Image.create_empty(int(ART_SIZE.x) + 2 * w, h, false, Image.FORMAT_RGBA8)
	var x := 0
	for img in parts:
		all.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i(x, 0)); x += img.get_width()
	all.fix_alpha_edges()
	var r: Array = d["mirror"]["rect"]
	side_mirror = _corners(r); side_w = float(w)
	side_gear = _corners(d["gear"]) if d.has("gear") else Rect2()
	wide_tex = ImageTexture.create_from_image(all)
	door = d.get("door_mirror", {})
	_door_outline.clear(); _door_uv.clear()
	if door.is_empty(): return
	var g := _corners(door["rect"])
	for o in door["outline"]:
		var q := (_pt(o) - g.position) / g.size
		_door_outline.append(_pt(o)); _door_uv.append(Vector2(1.0 - q.x, q.y))

## The door mirror's glass in window pixels, empty unless the side art shows it and part of it lies inside the window.
func door_rect() -> Rect2:
	if door.is_empty() or not sides_shown(): return Rect2()
	var a := art_rect(); var k := a.size.x / ART_SIZE.x; var g := _corners(door["rect"])
	var r := Rect2(a.position + g.position * k, g.size * k)
	return r if r.intersects(Rect2(Vector2.ZERO, screen_size())) else Rect2()

## The side art is drawn: switched on, the car has it and the window leaves room beside the 4:3 picture.
func sides_shown() -> bool:
	return sides_on and wide_tex != null and art_rect().position.x > 0.0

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

## Art pixels the HUD map moves outwards (hud.gd): with the side art to the window's right edge, at most to the art's end.
func map_shift() -> float:
	if not sides_shown(): return 0.0
	var a := art_rect()
	return minf(a.position.x * ART_SIZE.x / a.size.x, side_w)

## [x0, y0, x1, y1], corners inclusive (toolkit/docs/FORMATS.md), as a rectangle.
static func _corners(r: Array) -> Rect2:
	return Rect2(float(r[0]), float(r[1]), float(r[2]) - float(r[0]) + 1.0, float(r[3]) - float(r[1]) + 1.0)

## The mirror rectangle in art coordinates: the game's, or the completed one of the side art.
func _mirror_art() -> Rect2:
	return side_mirror if sides_shown() else _corners((info["mirror"] as Dictionary)["rect"])

## Horizontal fov (degrees) of the mirror camera: `game_fov` across the game's rectangle; a completed mirror keeps that
## picture's scale and sees further to both sides, straight back stays in its middle.
func mirror_fov(game_fov: float) -> float:
	if not loaded() or not sides_shown(): return game_fov
	var widen := side_mirror.size.x / _corners((info["mirror"] as Dictionary)["rect"]).size.x
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(game_fov) * 0.5) * widen))

## The mirror rectangle in window pixels.
func mirror_rect() -> Rect2:
	if not loaded(): return Rect2()
	var r := _mirror_art()
	var a := art_rect(); var k := a.size.x / ART_SIZE.x
	return Rect2(a.position + r.position * k, r.size * k)

func _process(_dt: float) -> void:
	if car != null and car.gear != _gear_now: _gear_from = _gear_now; _gear_now = car.gear
	if visible and loaded(): queue_redraw()

func _draw() -> void:
	var a := art_rect(); var w := screen_size()
	var sides := sides_shown() and loaded() and car != null
	# borders beside (or above and below) the 4:3 picture; with side art only beyond it
	var reach := side_w * a.size.x / ART_SIZE.x if sides else 0.0
	if a.position.x > reach:
		draw_rect(Rect2(0, 0, a.position.x - reach, w.y), BORDER_COLOR)
		draw_rect(Rect2(a.end.x + reach, 0, w.x - a.end.x - reach, w.y), BORDER_COLOR)
	if a.position.y > 0.0:
		draw_rect(Rect2(0, 0, w.x, a.position.y), BORDER_COLOR)
		draw_rect(Rect2(0, a.end.y, w.x, w.y - a.end.y), BORDER_COLOR)
	if not loaded() or car == null: return
	var k := a.size.x / ART_SIZE.x
	draw_set_transform(a.position, 0.0, Vector2(k, k))     # from here on: 640x480 art coordinates
	# rear-view mirror (0x5b040 blits it before the dashboard is drawn over it); left and right swapped
	if mirror_texture != null:
		var mr := _mirror_art()
		draw_set_transform(a.position + Vector2(mr.end.x, mr.position.y) * k, 0.0, Vector2(-k, k))
		draw_texture_rect(mirror_texture, Rect2(Vector2.ZERO, mr.size), false)
		draw_set_transform(a.position, 0.0, Vector2(k, k))
	# Reloaded: dashboard, wheel and gear lever × dash_mod, the needles × instr_mod (cockpit light, both
	# WHITE with "Cockpit light" 0: the picture of before)
	if sides and door_texture != null and door_rect().has_area():      # behind the art, whose seal covers the outline
		draw_colored_polygon(_door_outline, Color.WHITE, _door_uv, door_texture)
	if sides: draw_texture(wide_tex, Vector2(-side_w, 0.0), dash_mod)
	else: _shape_at("dash", Vector2.ZERO, dash_mod)
	# steering wheel frame by |steering| (car +0x18, 0x31789), side by its sign; the game's negative = left,
	# Reloaded's steer is positive to the left
	var wheel: Dictionary = info["wheel"]
	var limits: Array = wheel["limits"]
	var st := absf(car.steer); var f := 0
	while f < limits.size() and st >= float(limits[f]): f += 1
	var side: Dictionary = wheel["left" if car.steer > 0.0 else "right"]
	_shape(str((side["wheel"] as Array)[f]), dash_mod)
	# gauge faces over the wheel, then the needles, then the parts of the wheel that cover the gauges (0x31a0b)
	_shape("tach", dash_mod); _shape("sped", dash_mod)   # rectangular bitmaps with dash around the dial: lit like the dash
	_tach(); _speedo()
	_shape(str((side["tach"] as Array)[f]), dash_mod); _shape(str((side["speedo"] as Array)[f]), dash_mod)
	_gear_lever()
	draw_set_transform(a.position, 0.0, Vector2(k, k))     # (the lever may have moved it)
	_lights()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## A shape at its own position (header +0xc/+0xe).
## `mod`: Reloaded's cockpit light (dash_mod / instr_mod; WHITE = the unlit art).
func _shape(n: String, mod := Color.WHITE) -> void:
	if not tex.has(n): return
	var s: Dictionary = (info["shapes"] as Dictionary)[n]
	draw_texture(tex[n], Vector2(float(s["x"]), float(s["y"])), mod)

func _shape_at(n: String, p: Vector2, mod := Color.WHITE) -> void:
	if tex.has(n): draw_texture(tex[n], p, mod)

## A shape centred on p the way 0x2e6b2 does it: p - (w / 2, h / 2) in whole pixels.
func _shape_centred(n: String, p: Vector2i, mod := Color.WHITE) -> void:
	if not tex.has(n): return
	var s: Dictionary = (info["shapes"] as Dictionary)[n]
	_shape_at(n, Vector2(p - Vector2i(int(s["w"]) / 2, int(s["h"]) / 2)), mod)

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
	var col := Color8(int(rgb[0]), int(rgb[1]), int(rgb[2])) * instr_mod   # Reloaded: backlit (cockpit light)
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
		_shape_at(n, Vector2(x, int(dg["y"])), dash_mod)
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
	if sides_shown() and side_gear.has_area():
		# Reloaded: with the side art in the middle of the place the map has when it is on (hud.gd). Only the gate's
		# framed field: the rest of its picture is the dashboard round the old place
		var a := art_rect(); var k := a.size.x / ART_SIZE.x
		var at := GameHud.MAP_BUF_AT + ((GameHud.MAP_BUF_SIZE - side_gear.size) * 0.5).floor() + Vector2(map_shift(), 0.0)
		draw_set_transform(a.position + (at - side_gear.position) * k, 0.0, Vector2(k, k))
		var s: Dictionary = (info["shapes"] as Dictionary)[g["gate"]]
		draw_texture_rect_region(tex[g["gate"]], side_gear,
				Rect2(side_gear.position - Vector2(float(s["x"]), float(s["y"])), side_gear.size), dash_mod)
	else: _shape(str(g["gate"]), dash_mod)
	var boot: Array = g["boot"]
	if boot.size() == 3 and tex.has(str(g["knob"])):
		# leather boot in three sizes and the knob, spread from the pivot to 3/4 of the way to the knob position
		var step := Vector2i((knob.x - pv.x) / 4, (knob.y - pv.y) / 4)   # sar 2 rounded towards zero
		var parts: Array = boot + [g["knob"]]
		for i in parts.size(): _shape_centred(str(parts[i]), pv + step * i, dash_mod)
	else:
		_shape_centred(str(g["knob"]), knob, dash_mod)

## Radar detector (0x30214): big light at p2, five small ones at p3..p7; lit up to the level.
func _lights() -> void:
	var l: Dictionary = info["lights"]
	_shape_at(str(l["big_on"] if RADAR_LEVEL > 0 else l["big_off"]), _pt(l["big"]), dash_mod)
	var small: Array = l["small"]
	for i in small.size():
		_shape_at(str(l["small_on"] if i < RADAR_LEVEL else l["small_off"]), _pt(small[i]), dash_mod)

## ---- Cockpit light (Reloaded only, see the constants at the top and docs/LIGHTING.md 1.9) ----

## The light probe: a SubViewport (PROBE_PX, HDR: the texture keeps linear values above 1) in the main world with its
## own orthographic camera (cull mask PROBE_LAYERS) looking straight at two matte white quads side by side. Off until
## update_light switches it on (cockpit view only, like the mirror).
func _build_probe() -> void:
	_rd = RenderingServer.get_rendering_device()
	RenderingServer.frame_post_draw.connect(_probe_request)
	probe_vp = SubViewport.new(); probe_vp.name = "light_probe"
	probe_vp.size = PROBE_PX; probe_vp.use_hdr_2d = true; probe_vp.transparent_bg = false
	probe_vp.positional_shadow_atlas_size = 0    # no omni / spot shadows here (they only cast the cars: not needed)
	probe_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(probe_vp)
	probe_env = Environment.new()
	probe_env.background_mode = Environment.BG_COLOR; probe_env.background_color = Color.BLACK
	probe_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	probe_env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	probe_env.tonemap_mode = Environment.TONE_MAPPER_LINEAR; probe_env.tonemap_exposure = 1.0
	probe_root = Node3D.new(); probe_root.name = "probe"; probe_vp.add_child(probe_root)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.WHITE; mat.roughness = 1.0; mat.metallic = 0.0; mat.metallic_specular = 0.0
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED; mat.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT
	mat.disable_fog = true
	var qm := QuadMesh.new(); qm.size = Vector2(PROBE_QUAD, PROBE_QUAD)   # faces +z
	for i in 2:
		var q := MeshInstance3D.new(); q.name = "probe_all" if i == 0 else "probe_sun"
		q.mesh = qm; q.material_override = mat
		q.layers = PROBE_ALL_LAYER if i == 0 else PROBE_SUN_LAYER
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		q.position = Vector3((i - 0.5) * PROBE_QUAD, 0.0, 0.0)
		probe_root.add_child(q)
	probe_cam = Camera3D.new(); probe_cam.name = "probe_cam"
	probe_cam.projection = Camera3D.PROJECTION_ORTHOGONAL; probe_cam.keep_aspect = Camera3D.KEEP_HEIGHT
	probe_cam.size = PROBE_QUAD * 0.8      # 0.16 x 0.08 m: inside both quads, no background pixel
	probe_cam.near = 0.05; probe_cam.far = 0.6; probe_cam.position = Vector3(0, 0, 0.3)
	# + layer 1: Godot drops every light whose own `layers` (default 1: the sun, pool and car lights) are not in the
	# camera's cull mask (found 2026-12-10: with PROBE_LAYERS alone only the ambient reached the quads). The track and
	# props are on layer 1 too, but nothing of them lies in this 0.55 m deep box inside the car (the quads are opaque
	# and fill the picture, anything behind them is hidden).
	probe_cam.cull_mask = PROBE_LAYERS | 1; probe_cam.environment = probe_env
	probe_root.add_child(probe_cam); probe_cam.current = true

## The probe normal for camera `cam`: the camera's up tilted PROBE_TILT_DEG back towards the driver (also without a
## probe, headless).
static func probe_normal(cam: Camera3D) -> Vector3:
	var b := cam.global_transform.basis.orthonormalized()
	var t := deg_to_rad(PROBE_TILT_DEG)
	return (b.y * cos(t) + b.z * sin(t)).normalized()

## RenderingServer.frame_post_draw: the probe rendered this frame; ask the GPU for its picture without waiting
## (RenderingDevice.texture_get_data_async: the data arrives in _probe_data 2 frames later, probe_lag).
## get_image would stall the CPU until the GPU finished the whole frame (measured 4.8 ms of an 8.9 ms frame).
func _probe_request() -> void:
	if _rd == null or not _probe_due or _probe_frames < 1 or _probe_pending > 4: return
	var tex := RenderingServer.texture_get_rd_texture(probe_vp.get_texture().get_rid())
	if not tex.is_valid(): return
	_probe_pending += 1
	_rd.texture_get_data_async(tex, 0, _probe_data.bind(_probe_gen, Engine.get_frames_drawn()))

## The probe's picture from the GPU (half or full floats, RGBA or RGB): the means of both quads into _meas_*.
func _probe_data(data: PackedByteArray, gen: int, frame: int) -> void:
	_probe_pending -= 1
	if gen != _probe_gen: return           # requested before the probe was switched off: stale
	probe_lag = Engine.get_frames_drawn() - frame
	var w := PROBE_PX.x; var h := PROBE_PX.y
	@warning_ignore("integer_division")
	var bpp := data.size() / (w * h)
	if not (bpp in [6, 8, 12, 16]): return
	var half := bpp == 8 or bpp == 6
	var sz := 2 if half else 4
	var q := [Color(0, 0, 0), Color(0, 0, 0)]
	for side in 2:
		for g in PROBE_SAMPLES * PROBE_SAMPLES:
			var px := _sample_xy(side, g)
			var o := (px.y * w + px.x) * bpp
			for i in 3:
				q[side][i] += data.decode_half(o + i * sz) if half else data.decode_float(o + i * sz)
	_probe_set(q[0] / float(PROBE_SAMPLES * PROBE_SAMPLES), q[1] / float(PROBE_SAMPLES * PROBE_SAMPLES))

## Pixel g (0 ... PROBE_SAMPLES² - 1) of the sample grid of quad `side` (0 = "all" on the left, 1 = "sun"): evenly
## spread inside the quad's half of the picture, 2 pixels off its edges.
static func _sample_xy(side: int, g: int) -> Vector2i:
	@warning_ignore("integer_division")
	var hw := PROBE_PX.x / 2
	var gx := g % PROBE_SAMPLES
	@warning_ignore("integer_division")
	var gy := g / PROBE_SAMPLES
	var fx := 2.0 + (float(hw) - 5.0) * float(gx) / float(PROBE_SAMPLES - 1)
	var fy := 2.0 + (float(PROBE_PX.y) - 5.0) * float(gy) / float(PROBE_SAMPLES - 1)
	return Vector2i(side * hw + roundi(fx), roundi(fy))

## A measurement: the "all" quad `all` and the "sun" quad `sun_only` (linear colours) into _meas_sun / _meas_lamp.
func _probe_set(all: Color, sun_only: Color) -> void:
	_meas_sun = Color(sun_only.r, sun_only.g, sun_only.b)
	_meas_lamp = Color(maxf(all.r - sun_only.r, 0.0), maxf(all.g - sun_only.g, 0.0), maxf(all.b - sun_only.b, 0.0))
	_meas_ok = true

## The same from a probe picture read with get_image (Compatibility renderer).
func _probe_store(img: Image) -> void:
	var q := [Color(0, 0, 0), Color(0, 0, 0)]
	for side in 2:
		for g in PROBE_SAMPLES * PROBE_SAMPLES:
			var px := _sample_xy(side, g)
			var c := img.get_pixel(px.x, px.y)
			q[side] += Color(c.r, c.g, c.b)
	_probe_set(q[0] / float(PROBE_SAMPLES * PROBE_SAMPLES), q[1] / float(PROBE_SAMPLES * PROBE_SAMPLES))

## Light (linear colour) the unshadowed probe quad with normal `n` gets from ambient `amb` (colour × energy) and a
## sun of colour × energy `sun` in direction `to_sun` (unit, towards the sun): amb + sun × max(n · to_sun, 0)
## (Godot, albedo 1, Lambert: a directional light gives energy × N·L, the colour ambient its energy).
static func probe_light(n: Vector3, amb: Color, sun: Color, to_sun: Vector3) -> Color:
	var c := amb + sun * maxf(n.dot(to_sun), 0.0); c.a = 1.0
	return c

## Daylight reference of track `track` for the probe normal `n`: probe_light under the track's STANDARD scene
## light at default sliders (ambient, sun, colours, sun_rot; brightness, low-sun floor and shadow contrast as
## SceneLight.apply does them). The light the dashboard art is taken to be painted for: the measurement divided by it is
## 1 in open sun on the standard variant whatever the car's heading, below 1 in shadow, tunnels, evening and night.
## Its luminance, at least 0.05. The day tracks' standard and R variant `v` take their day light
## (SceneLight.DAY_SCENE); the T variants and the night track TR4 the LIGHT_SCENE entry alone, the day
## they were measured against.
static func probe_ref(track: String, n: Vector3, v: String = "") -> float:
	var day := SceneLight.day_on(track, v) and not bool(SceneLight.light_scene(track, v).get("dark", false))
	var ls := SceneLight.light_scene(track, "", day)
	var rot: Vector3 = ls.get("sun_rot", SceneLight.SUN_ROTATION_DEG)
	var to_sun := Basis.from_euler(rot * (PI / 180.0)).z.normalized()
	var sin_el := to_sun.y
	var l := SceneLight.entry_light(ls, 1.0) * float(ls.get("brightness", 1.0))
	l = SceneLight.shadow_floor(l, sin_el, SceneLight.SHADOW_MIN_DEFAULT * float(ls.get("shadow_min", 1.0)))
	l = SceneLight.contrast_light(l, sin_el, clampf(float(ls.get("contrast", 0.0)), -1.0, 1.0))
	var amb: Color = ls.get("ambient_color", SceneLight.AMBIENT_COLOR)
	var sc: Color = ls.get("sun_color", Color.WHITE)
	if day: amb = amb.srgb_to_linear(); sc = sc.srgb_to_linear()     # as the probe's picture shows them (white: the same)
	return maxf(_lum(probe_light(n, amb * l.x, sc * l.y, to_sun)), 0.05)

## Factor of a scene on the sun / ambient part of the cockpit light: LIGHT_SCENE "cockpit" of track and variant, else
## COCKPIT_DARK in a dark scene ("dark"), else 1.
static func scene_factor(track: String, v: String) -> float:
	var ls := SceneLight.light_scene(track, v)
	return float(ls.get("cockpit", COCKPIT_DARK if bool(ls.get("dark", false)) else 1.0))

## Luminance (Rec. 709 weights) of a light colour.
static func _lum(c: Color) -> float:
	return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b

## The next update_light takes the light at once, without the low-pass (track or variant change).
func reset_light() -> void:
	_light_snap = true

## Per frame (main.gd _tunnel_light, after TrackLights.update): takes the probe's latest measurement (_probe_data, from
## the render 2 frames ago) or the fallback, works out dash_mod and instr_mod, then puts the probe in front of camera
## `cam` for this frame's render and switches its viewport on or off (cockpit view shown, "Cockpit light" > 0,
## probe_every > 0; off, it costs nothing).
func update_light(dt: float, sl: SceneLight, cam: Camera3D) -> void:
	if sl == null or cam == null: return
	var on := visible and light_strength > 0.0 and probe_every > 0 and probe_vp != null
	if not on:
		if probe_vp != null: probe_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		if _probe_frames > 0: _probe_gen += 1      # results still on their way are stale
		_probe_frames = 0; _probe_due = false
		if light_strength <= 0.0: dash_mod = Color.WHITE; instr_mod = Color.WHITE
		if not visible: return
	var snap := _light_snap or dt <= 0.0 or dt > 0.5
	_light_snap = false
	var n := probe_root.global_transform.basis.z.normalized() if probe_root != null else probe_normal(cam)
	var ref := probe_ref(sl.track_name, n, sl.variant)
	if not on: _meas_ok = false
	elif _rd == null and _probe_due and _probe_frames >= 2:
		# no RenderingDevice (Compatibility renderer): read the picture at once (stalls until the GPU is done)
		var t0 := Time.get_ticks_usec()
		var img := probe_vp.get_texture().get_image()
		probe_read_us = Time.get_ticks_usec() - t0
		if img != null and not img.is_empty(): _probe_store(img)
	probe_ok = _meas_ok
	var sun_c := _meas_sun; var lamp_c := _meas_lamp
	if not probe_ok:
		lamp_c = Color.BLACK
		# fallback: the same quad unshadowed in the current scene light (no shadows, no lamps)
		var to_sun := sl.sun.global_transform.basis.z.normalized() if sl.sun.is_inside_tree() else sl.sun.basis.z.normalized()
		var ac := sl.env.ambient_light_color; var sc := sl.sun.light_color
		if SceneLight.day_on(sl.track_name, sl.variant): ac = ac.srgb_to_linear(); sc = sc.srgb_to_linear()
		sun_c = probe_light(n, ac * sl.env.ambient_light_energy, sc * sl.sun.light_energy, to_sun)
	var scene := sun_c / ref
	var smx := maxf(scene.r, maxf(scene.g, scene.b))
	if smx > 1.0: scene = scene / smx                   # at most the daylight reference ("Brightness" > 1)
	scene = scene * scene_factor(sl.track_name, sl.variant)
	var lamps := lamp_c * (lamp_k / ref)
	probe_sun = sun_c / ref; probe_lamps = lamp_c / ref
	var c := Color(scene.r + lamps.r, scene.g + lamps.g, scene.b + lamps.b)
	# keep COCKPIT_TINT of the hue, never brighter than the painted art (largest channel at most 1)
	var y := _lum(c)
	c = Color(y, y, y).lerp(c, COCKPIT_TINT)
	var mx := maxf(c.r, maxf(c.g, c.b))
	if mx > 1.0: c = Color(c.r / mx, c.g / mx, c.b / mx)
	c.a = 1.0
	light_now = c if snap or PROBE_TAU <= 0.0 else light_now.lerp(c, 1.0 - exp(-dt / PROBE_TAU))
	light_now.a = 1.0
	# range compression: 1 - range × (1 - f) per channel (brightness and tint alike; sun 1 stays 1)
	light_dash = Color.WHITE.lerp(light_now, clampf(range_k, 0.0, 1.0)); light_dash.a = 1.0
	if light_strength > 0.0:
		var s := clampf(light_strength, 0.0, 1.0)
		dash_mod = Color.WHITE.lerp(light_dash, s)
		var iy := 1.0 - (1.0 - _lum(light_dash)) * COCKPIT_INSTR_DIM * s
		instr_mod = Color(iy, iy, iy)
	if light_label != null and absf(_lum(light_dash) - _label_lum) > 0.005:
		_label_lum = _lum(light_dash)
		light_label.text = "Cockpit light × %.2f (light %.2f, dash %.2f%s)" % [light_strength, _lum(light_now), _label_lum,
				"" if probe_ok else ", no probe"]
	if not on: return
	# the probe for this frame: PROBE_POS in the camera's frame, normal = up tilted PROBE_TILT_DEG back to the driver
	var b := cam.global_transform.basis.orthonormalized()
	var z := probe_normal(cam)
	var x := b.x                                       # z is in the camera's y-z plane: x ⟂ z
	probe_root.global_transform = Transform3D(Basis(x, z.cross(x), z),
			cam.global_position + b.x * PROBE_POS.x + b.y * PROBE_POS.y - b.z * PROBE_POS.z)
	probe_env.ambient_light_color = sl.env.ambient_light_color
	probe_env.ambient_light_energy = sl.env.ambient_light_energy
	_probe_n += 1
	_probe_due = probe_every <= 1 or _probe_n % probe_every == 0
	if probe_every <= 1: probe_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	elif _probe_due: probe_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	if _probe_due: _probe_frames += 1

## Game panel, Lighting → "Cockpit" (Reloaded only): "Cockpit light" (light_strength 0 ... 1, default 1,
## --cockpitlight=<k>; 0 = the dashboard exactly as the game draws it), "Cockpit light range" (range_k 0 ... 1,
## default COCKPIT_RANGE, --cockpitrange=<k>: share of the measured swing) and "Cockpit lamp light" (lamp_k 0 ...
## COCKPIT_LAMP_MAX, default 1, --cockpitlamps=<k>: × the measured lamp light). --cockpitprobe=<n>: the probe renders
## every n-th frame (default 1; 0 = probe off, the unshadowed fallback).
static func add_controls(box: VBoxContainer) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--cockpitlight="): Cockpit.light_strength = clampf(float(a.substr(15)), 0.0, 1.0)
		if a.begins_with("--cockpitrange="): Cockpit.range_k = clampf(float(a.substr(15)), 0.0, 1.0)
		if a.begins_with("--cockpitlamps="): Cockpit.lamp_k = clampf(float(a.substr(15)), 0.0, COCKPIT_LAMP_MAX)
		if a.begins_with("--cockpitprobe="): Cockpit.probe_every = maxi(int(a.substr(15)), 0)
		if a == "--cockpitsides=off": Cockpit.sides_on = false
	var sc := CheckBox.new(); sc.text = "Cockpit side art"; sc.button_pressed = Cockpit.sides_on
	sc.focus_mode = Control.FOCUS_NONE; sc.add_theme_font_size_override("font_size", 13)
	sc.tooltip_text = ("Cockpit view on a window wider than 4:3: the dashboard goes on to the left and right instead of\n"
		+ "ending in grey strips, for the cars that have side art. Off = the game's picture. --cockpitsides=off")
	sc.toggled.connect(func(on: bool) -> void: Cockpit.sides_on = on)
	box.add_child(sc)
	var yellow := Color(1, 0.85, 0.3)
	var mk := func(lo: float, hi: float, v: float, tip: String, on_change: Callable) -> Label:
		var l := Label.new(); l.add_theme_font_size_override("font_size", 13)
		l.add_theme_color_override("font_color", yellow)
		var s := HSlider.new(); s.min_value = lo; s.max_value = hi; s.step = 0.05; s.value = v
		s.focus_mode = Control.FOCUS_NONE; s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		s.tooltip_text = tip; l.tooltip_text = tip; l.mouse_filter = Control.MOUSE_FILTER_PASS
		s.value_changed.connect(on_change.bind(l)); on_change.call(v, l)
		var row := HBoxContainer.new(); box.add_child(row); row.add_child(l); row.add_child(s)
		return l
	Cockpit.light_label = mk.call(0.0, 1.0, Cockpit.light_strength,
		"Cockpit view: the dashboard (painted in daylight) takes the light measured at the driver's place:\n"
		+ "sun and shadows (trees, buildings, bridges, tunnels), ambient, evening / night scenes and the\n"
		+ "street / tunnel lamps; never brighter than the painted picture.\n"
		+ "The needles are backlit and dim only a little; the mirror is not changed.\n"
		+ "0 = off (the game's picture), 1 = full (default). 'light' = the measured light, 'dash' = what the\n"
		+ "dashboard gets after 'Cockpit light range' (1 = unchanged)",
		func(v: float, l: Label) -> void:
			Cockpit.light_strength = v; Cockpit._label_lum = -1.0; l.text = "Cockpit light × %.2f" % v)
	mk.call(0.0, 1.0, Cockpit.range_k,
		"Cockpit view: how much of the measured light swing the dashboard follows (brightness and colour):\n"
		+ "dash = 1 - range × (1 - light). Open sun always stays the painted picture.\n"
		+ "0 = the dashboard always like the original, 0.45 = default (tunnel ~0.7, never below 0.55),\n"
		+ "1 = the full measured light (tunnel ~0.3)",
		func(v: float, l: Label) -> void:
			Cockpit.range_k = v; Cockpit._label_lum = -1.0; l.text = "Cockpit light range × %.2f" % v)
	mk.call(0.0, COCKPIT_LAMP_MAX, Cockpit.lamp_k,
		"Cockpit view: × the light the street, tunnel and other track lamps (and car lights) give\n"
		+ "the dashboard, as measured by the light probe (0 = no lamp light, 1 = as measured, default)",
		func(v: float, l: Label) -> void:
			Cockpit.lamp_k = v; l.text = "Cockpit lamp light × %.2f" % v)
