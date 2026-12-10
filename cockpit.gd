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

## ---- Cockpit light (Reloaded only, docs/LIGHTING.md 1.9; the game draws the dashboard at full brightness always) ----
## The dashboard art is painted in daylight. Reloaded multiplies it per frame with a light colour taken from the
## scene (update_light): sun (energy, colour, elevation; a little brighter when it shines from ahead), ambient (with
## the tunnel darkness), the roof over the camera's node (tunnel / forest: no sun), the LIGHT_SCENE "dark" flag and
## the pool lights of track_lights.gd near the driver's eye. Normalised to the track's daylight reference
## (daylight_ref: the standard variant's level sunlit surface L at default sliders), capped at 1: never brighter
## than the painted bitmap. The needles are backlit: they
## dim only COCKPIT_INSTR_DIM of the way and keep no tint. The mirror (a real 3D render) is not touched.
## Panel "Cockpit light" (strength, 0 = exactly the old picture) and "Cockpit lamp light" (share of the lamps).
## All values are Reloaded guesses (untuned), none from the EXE.
## Default factor of a dark scene (LIGHT_SCENE "dark": every T variant, TR3, TR4, TR7) on the scene part of the light;
## a LIGHT_SCENE "cockpit" field replaces it (TR3, TR4, TR7). The lamps are not scaled by it.
const COCKPIT_DARK := 0.75
## Sun from ahead: the sun's part × (1 + this × dot(view direction (level), direction to the sun)); the dot is
## cos(elevation) × cos(heading difference), so a low sun ahead counts most. Capped at 1 overall: by day the picture
## stays the painted one with the sun ahead or to the side and dims a little with the sun behind.
const COCKPIT_SUN_FRONT := 0.25
## Share of the scene colour's hue kept (0 = grey light, 1 = the full sun / ambient / lamp colour).
const COCKPIT_TINT := 0.6
## Roof over the camera (node mode tunnel 4, 7, 9, 12, 13: 1; CL3's forest roof 8: COCKPIT_FOREST_SHADE): the sun's
## part × (1 - shade), smoothed over COCKPIT_SHADE_TAU (an underpass at speed is a short dip, no step).
const COCKPIT_FOREST_SHADE := 0.6
const COCKPIT_SHADE_TAU := 0.25
## Lamps: Σ over the pool lights (TrackLights.pool, with their current energy: strength, fades, flicker, frames)
## of light_energy × reach(d) × side(dir) × light colour × COCKPIT_LAMP_GAIN × "Cockpit lamp light" / ref, then a soft
## cap at COCKPIT_LAMP_CAP, then the asymmetric low-pass below.
## reach(d) = 1 / (1 + (d / COCKPIT_LAMP_NEAR)^4) (d = lamp to eye, m): about full within the near distance (a lamp
## beside the car, on a barrier or a post), half at it, almost nothing at twice it; bounded overhead (no spike);
## faded to 0 at the light's own omni_range (no pop when a pool light is handed over).
## side(dir) = smoothstep(COCKPIT_LAMP_BACK, 0, dot(view direction (level), direction to the lamp)): a lamp ahead,
## beside or above lights the dashboard (through the windscreen / side window), one behind the driver does not:
## the light builds while the lamp comes near and drops right after it passed (a sweep, not a slow swell).
## COCKPIT_LAMP_CAP: the summed lamps (share of the daylight reference) saturate softly towards it
## (cap × (1 - exp(-x / cap))): many lamps together light the dashboard to a level, never to daylight.
const COCKPIT_LAMP_GAIN := 0.15
const COCKPIT_LAMP_NEAR := 7.0
const COCKPIT_LAMP_BACK := -0.5
const COCKPIT_LAMP_CAP := 0.5
## Asymmetric low-pass of the lamp light (time constants, s): a lamp coming close lights the dashboard fast
## (ATTACK), a passed one lets go fast too (RELEASE): a short, clear sweep per lamp; the shape of the sweep comes from
## reach and side above, the low-pass only takes the edge off. Lamps closer together than about COCKPIT_LAMP_NEAR
## overlap in reach and add up to a level with a small ripple instead of strobing.
const COCKPIT_LAMP_ATTACK := 0.04
const COCKPIT_LAMP_RELEASE := 0.10
## The backlit needles dim this part of the way the dashboard dims (0 = never, 1 = like the dashboard).
const COCKPIT_INSTR_DIM := 0.15
const COCKPIT_LAMP_MAX := 2.0   # "Cockpit lamp light" slider maximum

static var light_strength := 1.0   # "Cockpit light" (--cockpitlight=<k>, 0 ... 1; 0 = the unlit picture of before)
static var lamp_k := 1.0           # "Cockpit lamp light" (--cockpitlamps=<k>, 0 ... COCKPIT_LAMP_MAX)
static var light_label: Label      # "Cockpit light" label: shows the current factor
var dash_mod := Color.WHITE        # modulate of the dashboard, wheel and gear lever (update_light)
var instr_mod := Color.WHITE       # modulate of the needles only (all bitmaps are rectangles with dash around them: dash_mod)
var light_now := Color.WHITE       # the full light colour before the strength (label, verify)
var _shade := 0.0                  # roof over the camera, smoothed
var _lamp := Color.BLACK           # lamp light at the eye, smoothed
var lamp_raw := Color.BLACK        # lamp light at the eye before the smoothing (verify)
var _light_snap := true            # next update_light takes the values at once (car / track loaded)
static var _label_lum := -1.0   # the label's last shown light (static: the label is)

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = ART_FILTER

## Loads the cockpit of a car (PBS name, e.g. DVIPER). Returns "" or the reason why there is none.
func load_car(c: CarModel, name: String) -> String:
	car = c; car_name = name.trim_suffix("_tuned")
	info = {}; tex.clear(); hint = ""
	_gear_now = car.gear; _gear_from = car.gear
	_light_snap = true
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
	# Reloaded: dashboard, wheel and gear lever × dash_mod, the needles × instr_mod (cockpit light, both
	# WHITE with "Cockpit light" 0: the picture of before)
	_shape_at("dash", Vector2.ZERO, dash_mod)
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
	_shape(str(g["gate"]), dash_mod)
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

## Daylight reference of track `track`: L = (ambient + sun × sin(elevation)) × brightness of its standard variant's
## LIGHT_SCENE entry at default sliders (SceneLight.scene_light / scene_brightness; the shadow floor and the shadow
## contrast keep L). The light a level sunlit surface gets there, which the dashboard art is taken to be painted for.
static func daylight_ref(track: String) -> float:
	var base := SceneLight.scene_light(track, 1.0)
	var rot: Vector3 = SceneLight.light_scene(track).get("sun_rot", SceneLight.SUN_ROTATION_DEG)
	var l := (base.x + base.y * maxf(sin(deg_to_rad(-rot.x)), 0.0)) * SceneLight.scene_brightness(track, 1.0)
	return maxf(l, 0.05)

## Factor of a scene on the scene part of the cockpit light: LIGHT_SCENE "cockpit" of track and variant, else
## COCKPIT_DARK in a dark scene ("dark"), else 1.
static func scene_factor(track: String, v: String) -> float:
	var ls := SceneLight.light_scene(track, v)
	return float(ls.get("cockpit", COCKPIT_DARK if bool(ls.get("dark", false)) else 1.0))

## One step of the lamp light's asymmetric low-pass, per channel: towards a brighter `target` with
## COCKPIT_LAMP_ATTACK, towards a darker one with COCKPIT_LAMP_RELEASE (`dt` s).
static func lamp_smooth(prev: Color, target: Color, dt: float) -> Color:
	var o := prev
	for i in 3:
		var tau := COCKPIT_LAMP_ATTACK if target[i] > prev[i] else COCKPIT_LAMP_RELEASE
		o[i] = lerpf(prev[i], target[i], 1.0 - exp(-dt / tau))
	o.a = 1.0
	return o

## Luminance (Rec. 709 weights) of a light colour.
static func _lum(c: Color) -> float:
	return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b

## The next update_light takes the light at once, without smoothing (track or variant change).
func reset_light() -> void:
	_light_snap = true

## Per frame (main.gd _tunnel_light, after TrackLights.update): the light colour of the dashboard from the scene `sl`
## (environment ambient incl. tunnel darkness, sun energy / colour / direction), the camera `cam` (view direction and
## eye), the roof over the camera's node `seg` of `road` and the pool lights of `tl`. Sets dash_mod and instr_mod.
func update_light(dt: float, sl: SceneLight, tl: TrackLights, cam: Camera3D, road: TrackRoad, seg: int) -> void:
	if sl == null or cam == null: return
	var snap := _light_snap or dt <= 0.0 or dt > 0.5
	_light_snap = false
	# roof over the camera: no sun under it (smoothed)
	var m := TrackModes.mode_at(road, seg) if road != null else 3
	var roof := 1.0 if TrackModes.is_tunnel(m) else (COCKPIT_FOREST_SHADE if m in TrackModes.COVERED_EXTRA else 0.0)
	_shade = roof if snap else lerpf(_shade, roof, 1.0 - exp(-dt / COCKPIT_SHADE_TAU))
	# scene: ambient (its colour) + sun × sin(elevation) × (1 + COCKPIT_SUN_FRONT × front) × (1 - shade) (its colour)
	var to_sun := sl.sun.global_transform.basis.z.normalized() if sl.sun.is_inside_tree() else sl.sun.basis.z.normalized()
	var fwd := -cam.global_transform.basis.z; fwd.y = 0.0
	var front := fwd.normalized().dot(to_sun) if fwd.length_squared() > 1e-6 else 0.0
	var sun_part := sl.sun.light_energy * maxf(to_sun.y, 0.0) * maxf(1.0 + COCKPIT_SUN_FRONT * front, 0.0) * (1.0 - _shade)
	var scene := sl.env.ambient_light_color * sl.env.ambient_light_energy + sl.sun.light_color * sun_part
	var ref := daylight_ref(sl.track_name)
	scene = scene / ref
	var smx := maxf(scene.r, maxf(scene.g, scene.b))
	if smx > 1.0: scene = scene / smx                   # at most the daylight reference (sun ahead, "Brightness" > 1)
	scene = scene * scene_factor(sl.track_name, sl.variant)
	# lamps near the eye (the pool lights with their current energy and colour)
	var lamp := Color.BLACK
	if tl != null and TrackLights.enabled and lamp_k > 0.0:
		var eye := cam.global_position
		var lfwd := fwd.normalized() if fwd.length_squared() > 1e-6 else Vector3.ZERO
		for p in TrackLights.POOL_SIZE:
			var l := tl.pool[p]
			if tl.pool_lamp[p] < 0 or not l.visible or l.light_energy <= 0.0: continue
			var to := l.global_position - eye
			var d := to.length()
			if d >= l.omni_range: continue
			var w := 1.0 - pow(d / l.omni_range, 4.0)
			var e := l.light_energy * w * w / (1.0 + pow(d / COCKPIT_LAMP_NEAR, 4.0))
			if d > 1e-3: e *= smoothstep(COCKPIT_LAMP_BACK, 0.0, lfwd.dot(to / d))
			lamp += l.light_color * e
		lamp = lamp * (COCKPIT_LAMP_GAIN * lamp_k / ref)
		var ly := _lum(lamp)                                # soft cap of the sum (COCKPIT_LAMP_CAP)
		if ly > 1e-6: lamp = lamp * (COCKPIT_LAMP_CAP * (1.0 - exp(-ly / COCKPIT_LAMP_CAP)) / ly)
	lamp.a = 1.0
	lamp_raw = lamp
	_lamp = lamp if snap else lamp_smooth(_lamp, lamp, dt)
	var c := Color(scene.r + _lamp.r, scene.g + _lamp.g, scene.b + _lamp.b)
	# keep COCKPIT_TINT of the hue, never brighter than the painted art (largest channel at most 1)
	var y := _lum(c)
	c = Color(y, y, y).lerp(c, COCKPIT_TINT)
	var mx := maxf(c.r, maxf(c.g, c.b))
	if mx > 1.0: c = Color(c.r / mx, c.g / mx, c.b / mx)
	c.a = 1.0
	light_now = c
	var s := clampf(light_strength, 0.0, 1.0)
	dash_mod = Color.WHITE.lerp(c, s)
	var iy := 1.0 - (1.0 - _lum(c)) * COCKPIT_INSTR_DIM * s
	instr_mod = Color(iy, iy, iy)
	if light_label != null and absf(_lum(c) - _label_lum) > 0.005:
		_label_lum = _lum(c)
		light_label.text = "Cockpit light × %.2f (now %.2f)" % [light_strength, _label_lum]

## Game panel, section "Lights, glow & post" (Reloaded only): "Cockpit light" (light_strength 0 ... 1, default 1,
## --cockpitlight=<k>; 0 = the dashboard exactly as the game draws it) and "Cockpit lamp light" (lamp_k 0 ...
## COCKPIT_LAMP_MAX, default 1, --cockpitlamps=<k>: the pool lights' share).
static func add_controls(box: VBoxContainer) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--cockpitlight="): Cockpit.light_strength = clampf(float(a.substr(15)), 0.0, 1.0)
		if a.begins_with("--cockpitlamps="): Cockpit.lamp_k = clampf(float(a.substr(15)), 0.0, COCKPIT_LAMP_MAX)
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
		"Cockpit view: the dashboard (painted in daylight) follows the scene's light: sun, ambient, tunnels,\n"
		+ "evening / night scenes and the street / tunnel lamps; never brighter than the painted picture.\n"
		+ "The needles are backlit and dim only a little; the mirror is not changed.\n"
		+ "0 = off (the game's picture), 1 = full (default). 'now' = the current light (1 = unchanged)",
		func(v: float, l: Label) -> void:
			Cockpit.light_strength = v; Cockpit._label_lum = -1.0; l.text = "Cockpit light × %.2f" % v)
	mk.call(0.0, COCKPIT_LAMP_MAX, Cockpit.lamp_k,
		"Cockpit view: how much the street, tunnel and other track lamps brighten the dashboard\n"
		+ "when the car passes them (× the lamps' energy at the driver's eye; 0 = no lamp light, default 1)",
		func(v: float, l: Label) -> void:
			Cockpit.lamp_k = v; l.text = "Cockpit lamp light × %.2f" % v)
