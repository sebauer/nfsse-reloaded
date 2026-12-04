## The game's 3D car model, read from the export of toolkit/nfsse/cfm.py (res://cars/model/<CAR>/<CAR>.json and the
## texture PNGs; EA data, git-ignored). Format: toolkit/docs/FORMATS.md "Car models", the game's use: toolkit/docs/EXE.md "Car model".
## Both ORIPs are built into ArrayMeshes at run time: model units × 1/128 m, game axes (x right, y up,
## z forward) with x negated into the Reloaded frame (x left), origin = the car's origin on the road (the tyres
## reach 3 units = 2.3 cm below it). The high-poly model's four wheels are separate nodes with 3D tyres in cut-out
## arches (see below): the front ones steer by the physics' front axle angle, all of them roll (visual only, see
## update()); the wheels stay on the road while the body pitches, rolls and heaves on a visual suspension (SPRING_HZ,
## HEAVE_HZ); in the air they hang down.
## The low-poly model is shown from LOD_DEPTH on, as in the game.
class_name CarMesh
extends Node3D

const MODEL_DIR := "res://cars/model"

## Rolling wheels (Reloaded, not in the game: the game swaps tyre pictures, 0x66148: 'tire1' standing below
## 0.1 m/s or with the axle flag bit 0, 'tire2'/'tire3' alternated per frame while rolling, 'tire4' above 30 m/s
## or with flag bit 1, wheelspin). Here the standing picture turns for real, angle += v / r × dt, r = the drawn
## tyre's radius (half the tyre quad's height, Viper 45 units = 0.35 m; the physics keeps PBS 0x60, 0.28 m), and
## fades into the 'tire4' blur picture while the turn per drawn frame crosses WHEEL_BLUR_FROM_DEG ...
## WHEEL_BLUR_FULL_DEG. A rim with n spokes aliases (wagon-wheel effect) from 180 / n degrees per frame: 60 for
## the Viper's three spokes, 36 for five. At 60 fps and r = 0.35 m: from 27 km/h, all blur at 53 km/h.
const WHEEL_BLUR_FROM_DEG := 20.0
const WHEEL_BLUR_FULL_DEG := 40.0

## Low-poly model (0x66d08 sets car +0x78e, 0x66880 then draws the ORIP +0x666 instead of +0x52e): when the car
## origin lies more than 0x1900 units of 1/128 m (50 m) in front of the camera (camera space depth +0x399), except
## for car slot 2 (the police car). The game does not draw the car at all nearer than 0x20 (0.25 m) or beyond
## 0x5a00 (180 m) or outside 2 × depth < |x| (not ported: Godot culls by the frustum).
const LOD_DEPTH := 0x1900 / 128.0

## Front wheel turn (Reloaded, departs from the game on purpose): both front wheels turn in every view about a kingpin
## (STEER_PIVOT) by the angle the physics gives the front axle (car.steer_eff, 0x40e05). The game turns only
## the wheel on the camera's side, none within 14° of the car's axis, by steering +0x18 / 32 × the morph's own turn
## (0x6634c, toolkit/docs/EXE.md "Car model"); the export keeps that turn as steer_full_deg, unused here.

## 3D wheels (Reloaded modernisation, not in the game). The game's wheel is two flat discs: the tyre quad with the
## rim picture (render group 'outside', drawn over the body) and the dark disc 'circ' further in; the body's side
## panels run flat through the wheel with the arch painted dark. Here each wheel is a cylinder instead (the original
## quad and 'circ' are not drawn): outer face = the tyre picture as on the quad (same (y, z) -> uv mapping),
## inner face = the same picture darkened by TYRE_INNER_DARK (seen from inside, so mirrored), tread band in the
## colour of the picture's outer ring with fine grooves, all at the drawn radius (roll_radius). Pixels of the
## picture that are transparent inside the disc show the sidewall colour. Width: the real car's tyre section width
## (TYRE_WIDTH, front / rear, the cars' stock tyres of the time), TYRE_WIDTH_DEFAULT for others; the 'circ' discs
## sit 0.24 ... 0.41 m inboard, and follow the same front/rear proportions (CZR1 31 / 43 units). The front wheels
## steer about a vertical axis STEER_PIVOT × width inboard of the outer face (the kingpin; the game's morph turns
## about the tyre quad's centre).
const TYRE_SEGMENTS := 32
const TYRE_WIDTH := {"DVIPER": [0.275, 0.335], "CZR1": [0.275, 0.315], "F512TR": [0.235, 0.295],
		"TSUPRA": [0.235, 0.255], "ANSX": [0.205, 0.225], "LDIABL": [0.245, 0.335], "MRX7": [0.225, 0.225],
		"P911": [0.205, 0.245]}
const TYRE_WIDTH_DEFAULT := 0.24
const TYRE_INNER_DARK := 0.45
const TYRE_GROOVES := 60
const STEER_PIVOT := 0.5

## Wheel arches and wells (Reloaded modernisation): per wheel a tube along the car's x axis, cross-section = the arch
## (y, z) profile: within ARCH_MARGIN + roll radius of the wheel centre along the car, up to the circle of that
## radius but never higher than the body's lowest upward-facing surface above it minus FENDER_MARGIN (found by
## vertical rays through the body triangles at ARCH_SAMPLES positions along the car × WELL_RAYS_X across the tube),
## down to the body's lowest point there. The tube runs from the body's side (tyre quad + body_gap) inboard by the
## depth the steered tyre needs (STEER_MAX_DEG at STEER_PIVOT, + WELL_CLEARANCE). STEER_MAX_DEG also limits the
## drawn front wheel angle (a real car locks at about 35°; the physics angle reaches 57° standing). The body shader discards every
## body pixel inside the tube (the side panels within the arch, the underside and the 'shad' strip in the well);
## a dark liner (WELL_COLOR, faces visible from inside only) closes the tube's roof, ends and inner side.
const ARCH_MARGIN := 0.04
const FENDER_MARGIN := 0.012
const ARCH_SAMPLES := 24                # = N in BODY_SHADER
const WELL_RAYS_X := 8
const STEER_MAX_DEG := 35.0
const WELL_CLEARANCE := 0.04
const WELL_COLOR := Color(0.045, 0.045, 0.05)

## Suspension travel (Reloaded modernisation, visual only; the game tilts the whole model, wheels included, by the
## lean, 0x66dd9). The wheels stay on the road; only the sprung part (node `sprung`: body_mesh + wells_mesh, so the
## arch cut-out, tested in the body mesh's own frame, moves with the body) pitches and rolls about `sprung_pivot` =
## (car centre in x, the wheel centres' mean height, halfway between the axles), so the body does not slide fore/aft
## over the wheels. The game's lean (pitch +0x369, roll ¾ of +0x365, 30 Hz steps) is the TARGET of a damped spring
## per axis, stepped exactly per drawn frame (any dt): natural frequency SPRING_HZ, damping ratio SPRING_ZETA
## (underdamped, about 13 % overshoot: the body settles with a small rebound after braking or a gear change).
## Travel: the game's tyres reach the fender (Viper tyre top 87 units, fender 85 ... 90), so there is no room to
## compress; the body is raised by RIDE_LIFT (a small gap above the tyres in the arches). Per wheel the body point
## above the tyre top may come down by at most RIDE_LIFT + the gap between the tyre and the body surface above it
## (vertical rays through all body triangles across the tyre width over the middle 80 % of its length; the
## smaller of the axle's two sides; 0 where the tyre already reaches through: Viper front 3.2 cm, MRX7 7 ... 8 cm,
## TSUPRA rear 0.7 cm, all others 0) and rise by at most EXTEND_MAX. A pose beyond that is scaled back (pitch and roll
## together) and the spring's speed dropped (bump stop): with 1.75 cm about 0.75 ... 0.85° pitch (Viper braking 1.6°:
## front gap) and 0.8 ... 1° roll, the game's
## targets reach 1.6 ... 2.3° braking, 1.5° accelerating, 3.5° roll. The low-poly model has no separate wheels:
## it is rotated as a whole about the same pivot, without the lift.
const SPRING_HZ := 1.7
const SPRING_ZETA := 0.55
const RIDE_LIFT := 0.0175
const EXTEND_MAX := 0.05

## Heave (Reloaded modernisation, visual only; the physics is untouched and the body is drawn where it puts it).
## h = the sprung part's height above its rest position relative to the wheels (+ extension, - compression), a damped
## spring of its own (HEAVE_HZ, HEAVE_ZETA, stepped like the pitch/roll spring). Clearance c = the car's height above
## the road plane (car.render_clearance(), interpolated like the drawn height): while c > AIR_EPS the target is
## DROOP_MAX (the unloaded suspension: the wheels hang down below the body, the tyre top stays well inside the arch,
## whose cut-out reaches down to the body's underside at about the axle height) and the wheels are drawn
## max(h, 0) below the body, never below the road (h <= c: on the way down the drooped tyres touch the road first and
## the body closes the gap). On the road the target is 0, the wheels stay on the road and the sprung part moves by h.
## Landing (c drops to 0 after more than AIR_EPS): the spring's speed is set so that its first swing compresses by
## LAND_COMPRESS × the fastest descent relative to the road since the apex (m/s, from the drawn clearance, so jumps
## and crest floats alike; the last frames are no measure: the landing tick covers only the rest of the drop and the
## interpolation smears it), then it rebounds. AL1 at full throttle: small hops 0.3 ... 3 m/s, the long jumps 13 ...
## 14 m/s (on the stop). Long jumps (the game snaps pitch to the road after more than
## 10 ticks, the nose having dropped in the air) also kick the pitch spring by LAND_PITCH × that snap (as a first
## swing): nose first compresses the front more. Travel per wheel (heave + pitch + roll together): the pitch/roll
## pose is limited first (as before, see SPRING_HZ), then h is clamped to what every wheel's travel leaves (bump
## stop, the heave speed dropped): pitch has priority, so a nose-first landing puts the front on the stop and the
## rear less deep. Most cars have only RIDE_LIFT (1.75 cm) of compression, the Viper front 4.95 cm, MRX7 8 ... 10 cm.
const HEAVE_HZ := 1.8
const HEAVE_ZETA := 0.4
const DROOP_MAX := 0.04
const AIR_EPS := 0.005
const LAND_COMPRESS := 0.004
const LAND_PITCH := 0.3

const TYRE_SHADER := """
shader_type spatial;
render_mode unshaded, cull_back;
uniform sampler2D tyre_still : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D tyre_blur : source_color, filter_linear_mipmap_anisotropic;
uniform float blur = 0.0;
uniform vec3 rubber = vec3(0.08);
uniform float inner_dark = 0.45;
uniform float grooves = 60.0;
varying vec3 wn;
void vertex() {
	wn = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}
void fragment() {
	// COLOR.r: 0 outer face, 0.5 inner face, 1 tread (UV.x around, UV.y across)
	if (COLOR.r > 0.75) {
		float g = smoothstep(0.35, 0.5, abs(fract(UV.x * grooves) - 0.5)) * step(0.12, UV.y) * step(UV.y, 0.88);
		float shade = 0.65 + 0.35 * clamp(normalize(wn).y, 0.0, 1.0);
		ALBEDO = rubber * shade * mix(1.0 - 0.35 * g, 0.88, blur);
	} else {
		vec4 c = mix(texture(tyre_still, UV), texture(tyre_blur, UV), blur);
		vec3 col = mix(rubber, c.rgb, step(0.5, c.a));
		ALBEDO = col * (COLOR.r > 0.25 ? inner_dark : 1.0);
	}
}
"""

const BODY_SHADER := """
shader_type spatial;
render_mode unshaded, cull_back;
const int N = 24;              // ARCH_SAMPLES
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform int wells = 0;
uniform vec4 well_a[4];             // sign of the side (model x), |x| of the inner end, centre z, half length
uniform float well_top[96];         // the arch's top per wheel at N points along the car (4 × N)
varying vec3 mpos;
void vertex() {
	mpos = VERTEX;
}
void fragment() {
	for (int i = 0; i < wells; i++) {
		vec4 a = well_a[i];
		float dz = mpos.z - a.z;
		if (mpos.x * a.x > a.y && abs(dz) < a.w) {
			float t = (dz / a.w * 0.5 + 0.5) * float(N - 1);
			int k = clamp(int(t), 0, N - 2);
			if (mpos.y < mix(well_top[i * N + k], well_top[i * N + k + 1], t - float(k))) discard;
		}
	}
	vec4 c = texture(albedo_tex, UV);
	if (c.a < 0.5) discard;
	ALBEDO = c.rgb;
}
"""

var car_name := ""
var unit := 1.0 / 128.0
var bbox_size := Vector3.ZERO           # the game's model box in metres (x width, y height, z length)
var wheels := {}                        # "fl" -> {pivot, spin, front, angle, mat, centre, radius, width}
var tail := []                          # [material, off texture, on texture] of textures with index 254
var tail_pedal := 10                    # brake lights on while the brake pedal +0x3b9 > this (0x66921)
var brake_lit := false
var high: Node3D                        # the high-poly model (ORIP +0x52e)
var low: Node3D                         # the low-poly model (ORIP +0x666), null if the export has none
var low_poly := false                   # car +0x78e
var police := false                     # car slot 2: never low-poly (Reloaded has no police)
var sprung: Node3D                      # body_mesh + wells_mesh of the high-poly model (suspension, see SPRING_HZ)
var sprung_pivot := Vector3.ZERO        # the sprung part's rotation centre (model frame)
var travel := []                        # per wheel [tyre top point (model frame), max compression m, max extension m, front]
var spring := [Vector2.ZERO, Vector2.ZERO]    # [angle, angular speed] per axis: x pitch, y roll (radians, as drawn)
var heave := Vector2.ZERO               # x: h (m, + = body up relative to the wheels), y: its speed (see HEAVE_HZ)
var clear_prev := 0.0                   # the clearance of the previous frame
var fall_rate := 0.0                    # the fastest descent relative to the road since the apex (in the air), m/s
var air_pitch := NAN                    # car.pitch while in the air for more than 0 ticks (landing pitch kick)
var wheel_drop := 0.0                   # as drawn: the wheels below their rest position (m)
var land_speed := 0.0                   # the descent speed of the last landing (m/s; verify/suspension.gd)

## The model of `car` or null if it has not been exported.
static func create(car: String) -> CarMesh:
	var js := _load_json(car)
	if js.is_empty(): return null
	var m := CarMesh.new()
	m.name = "car_mesh"
	m._build(js, "%s/%s" % [MODEL_DIR, car])
	return m

## The game's model box of `car` in metres (x width, y height, z length; EXE 0x65160 -> +0x64e, +0x652,
## +0x64a), Vector3.ZERO if the model has not been exported.
static func box_size(car: String) -> Vector3:
	var js := _load_json(car)
	if js.is_empty(): return Vector3.ZERO
	var sz: Array = js.models.high.get("bbox", {}).get("size_m", [0, 0, 0])
	return Vector3(sz[0], sz[1], sz[2])

static func _load_json(car: String) -> Dictionary:
	var path := "%s/%s/%s.json" % [MODEL_DIR, car, car]
	if not FileAccess.file_exists(path): return {}
	var js: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(js) != TYPE_DICTIONARY or not (js as Dictionary).get("models", {}).has("high"): return {}
	return js

func _build(js: Dictionary, dir: String) -> void:
	car_name = js.get("car", "")
	unit = float(js.get("scale", unit))
	var pal: Dictionary = js.get("palette", {})
	tail_pedal = int(pal.get("brake_pedal_above", tail_pedal))
	var off := _rgb(pal.get("tail_off_rgb", [61, 12, 12])); var on := _rgb(pal.get("tail_on_rgb", [251, 20, 20]))
	var mdl: Dictionary = js.models.high
	var sz: Array = mdl.get("bbox", {}).get("size_m", [0, 0, 0])
	bbox_size = Vector3(sz[0], sz[1], sz[2])
	high = Node3D.new(); high.name = "high"; add_child(high)
	_build_model(mdl, dir, off, on, high, true)
	if js.models.has("low"):
		low = Node3D.new(); low.name = "low"; low.visible = false; add_child(low)
		_build_model(js.models.low, dir, off, on, low, false)

## One ORIP into `root`; with `with_wheels` the wheel parts become pivot / spin nodes.
func _build_model(mdl: Dictionary, dir: String, off: Color, on: Color, root: Node3D, with_wheels: bool) -> void:
	# textures
	var texs := {}      # shape name -> {tex, alpha, on}
	var files: Dictionary = mdl.get("texture_files", {})
	for n in files:
		var f: Dictionary = files[n]
		var img := Image.load_from_file(ProjectSettings.globalize_path(dir + "/" + str(f.file)))
		if img == null or img.is_empty(): continue
		var on_img: Image = null
		if f.get("tail_mask") != null:
			var mask := Image.load_from_file(ProjectSettings.globalize_path(dir + "/" + str(f.tail_mask)))
			if mask != null and not mask.is_empty():
				on_img = img.duplicate() as Image
				for y in img.get_height():
					for x in img.get_width():
						if mask.get_pixel(x, y).r > 0.5: on_img.set_pixel(x, y, Color(on, 1.0))
				on_img.generate_mipmaps()
		img.generate_mipmaps()
		texs[n] = {"tex": ImageTexture.create_from_image(img), "alpha": bool(f.get("transparent", false)),
				"on": ImageTexture.create_from_image(on_img) if on_img else null}
	var tyres: Dictionary = mdl.get("tyre_textures", {})
	# body triangles in metres (Reloaded frame) for the arch rays; the tyre quads' corners and uvs per wheel
	var tris := PackedVector3Array()
	var quads := {}     # wheel key -> [positions, uvs] of the tyre quad
	for s: Dictionary in mdl.submeshes:
		var part: String = s.part
		if part.begins_with("wheel_"):
			if str(s.texture).begins_with("@") and not quads.has(part.substr(6)): quads[part.substr(6)] = [s.positions, s.uvs]
			continue
		if s.texture == null or str(s.texture) == "shad": continue
		for i in s.triangles: tris.append(_mv(s.positions[int(i)]))
	# wheels: pivot (steering, at the kingpin) -> spin (roll) -> the 3D tyre; arch and well per wheel
	var wheel_info: Dictionary = mdl.get("wheels", {}) if with_wheels else {}
	var well_a: Array[Vector4] = []
	var well_top := PackedFloat32Array()
	var liner := PackedVector3Array()
	var widths: Array = TYRE_WIDTH.get(car_name, [TYRE_WIDTH_DEFAULT, TYRE_WIDTH_DEFAULT])
	for k in wheel_info:
		var wi: Dictionary = wheel_info[k]
		var front: bool = k.begins_with("f")
		var centre := _mv(wi.centre)
		var sx := signf(centre.x) if centre.x != 0.0 else 1.0
		var r := float(wi.get("roll_radius", wi.get("radius", 40.0))) * unit
		var w := float(widths[0] if front else widths[1])
		var piv_in := STEER_PIVOT * w if front else 0.0
		var pivot := Node3D.new(); pivot.name = "wheel_" + k
		pivot.position = centre - Vector3(sx * piv_in, 0, 0); root.add_child(pivot)
		var spin := Node3D.new(); spin.name = "spin"; pivot.add_child(spin)
		var sm := ShaderMaterial.new(); var sh := Shader.new(); sh.code = TYRE_SHADER; sm.shader = sh
		var still: Variant = texs.get(str(tyres.get("tire1", "")), {}).get("tex")
		var blur: Variant = texs.get(str(tyres.get("tire4", "")), {}).get("tex")
		if still: sm.set_shader_parameter("tyre_still", still)
		sm.set_shader_parameter("tyre_blur", blur if blur else still)
		sm.set_shader_parameter("rubber", _rubber(still))
		sm.set_shader_parameter("inner_dark", TYRE_INNER_DARK)
		sm.set_shader_parameter("grooves", float(TYRE_GROOVES))
		var q: Array = quads.get(k, [])
		var mi := MeshInstance3D.new(); mi.name = "tyre_mesh"
		mi.mesh = _tyre_mesh(q, centre, sx, piv_in, w, r); mi.material_override = sm
		spin.add_child(mi)
		wheels[k] = {"pivot": pivot, "spin": spin, "front": front, "angle": 0.0, "mat": sm, "centre": centre,
				"radius": r, "width": w}
		# suspension travel: the gap between the tyre and the body surface above it (rays across the tyre's width,
		# over the middle 80 % of its length), 0 where the tyre already reaches through
		var gap := INF
		for i in 9:
			var dz := r * 0.8 * (-1.0 + 2.0 * i / 8.0)
			for j in 5:
				var x := sx * (absf(centre.x) - w * j / 4.0)
				var hit := _ray(tris, x, centre.z + dz, centre.y, true, 0.0)
				if hit < INF: gap = minf(gap, hit - (centre.y + sqrt(r * r - dz * dz)))
		gap = maxf(gap, 0.0) if gap < INF else 0.0
		travel.append([centre + Vector3(0, r, 0), gap + RIDE_LIFT, EXTEND_MAX, front])
		# the well: from the body side inboard as deep as the steered tyre reaches
		var th := deg_to_rad(STEER_MAX_DEG) if front else 0.0
		var depth := maxf(w, piv_in + (w - piv_in) * cos(th) + r * sin(th)) + WELL_CLEARANCE
		var x_out := absf(centre.x) + float(wi.get("body_gap", 0.0)) * unit + 0.005
		var x_in := absf(centre.x) - depth
		var arch := r + ARCH_MARGIN
		var tops := PackedFloat32Array()
		for i in ARCH_SAMPLES:
			var dz := arch * (-1.0 + 2.0 * i / (ARCH_SAMPLES - 1))
			var z := centre.z + dz
			var top := centre.y + sqrt(maxf(arch * arch - dz * dz, 0.0))
			for j in WELL_RAYS_X:
				var x := sx * lerpf(x_in, x_out, float(j) / (WELL_RAYS_X - 1))
				var hit := _ray(tris, x, z, centre.y, true)
				if hit < INF: top = minf(top, hit - FENDER_MARGIN)
			tops.append(top)
		# the bottom of the well's front and rear wall: the body's underside there (the lowest downward ray hit
		# across the tube), the axle height where the body has none
		var y_bot := Vector2(centre.y, centre.y)
		for e in 2:
			var z := centre.z + (arch if e == 1 else -arch) * 0.98
			for j in WELL_RAYS_X:
				var x := sx * lerpf(x_in, x_out, float(j) / (WELL_RAYS_X - 1))
				var hit := _ray(tris, x, z, centre.y, false)
				if hit > -INF: y_bot[e] = minf(y_bot[e], hit)
		well_a.append(Vector4(sx, x_in, centre.z, arch))
		well_top.append_array(tops)
		liner.append_array(_liner(tris, sx, x_in, x_out, centre.z, arch, y_bot, tops))
	# the same travel on both sides of an axle (the models are not quite symmetrical): the smaller one
	for t: Array in travel:
		for o: Array in travel:
			if o[3] == t[3]: t[1] = minf(t[1], o[1])
	# the sprung part: body and well liners, about the wheel centres' mean height halfway between the axles
	var body_root := root
	if with_wheels and not wheels.is_empty():
		var lo := Vector3(INF, INF, INF); var hi := -lo
		for k in wheels:
			var c: Vector3 = wheels[k].centre
			lo = lo.min(c); hi = hi.max(c)
		sprung_pivot = Vector3(0, (lo.y + hi.y) * 0.5, (lo.z + hi.z) * 0.5)
		sprung = Node3D.new(); sprung.name = "sprung"; root.add_child(sprung)
		sprung.position.y = RIDE_LIFT
		body_root = sprung
	while well_a.size() < 4: well_a.append(Vector4(1, 1e6, 0, 0))
	well_top.resize(ARCH_SAMPLES * 4)
	if liner.size() > 0:
		var lm := StandardMaterial3D.new(); lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		lm.albedo_color = WELL_COLOR
		var arr := []; arr.resize(Mesh.ARRAY_MAX); arr[Mesh.ARRAY_VERTEX] = liner
		var lam := ArrayMesh.new(); lam.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		lam.surface_set_material(0, lm)
		var li := MeshInstance3D.new(); li.mesh = lam; li.name = "wells_mesh"; body_root.add_child(li)
	# body: one ArrayMesh, a surface per texture; the tyre quads and the inner discs 'circ' are replaced by the
	# 3D tyres (only where the wheel was built)
	var body := ArrayMesh.new()
	var body_sh := Shader.new(); body_sh.code = BODY_SHADER
	var mats := {}      # texture -> ShaderMaterial (shared by its submeshes)
	for s: Dictionary in mdl.submeshes:
		var part: String = s.part
		var tn: Variant = s.texture
		if tn == null: continue
		if part.begins_with("wheel_") and (wheels.has(part.substr(6)) or str(tn).begins_with("@")): continue
		var t := str(tn)
		if t == "@frntires" or t == "@rertires": continue
		if not mats.has(t):
			var tex: Texture2D = null
			if t.begins_with("@"):
				# a texture entry without a shape (F512TR 'red' at the tail): ASSUMED flat tail light colour
				var im := Image.create(1, 1, false, Image.FORMAT_RGBA8); im.fill(Color(off, 1.0))
				tex = ImageTexture.create_from_image(im)
			elif texs.has(t): tex = texs[t].tex
			if tex == null: continue
			var bm := ShaderMaterial.new(); bm.shader = body_sh
			bm.set_shader_parameter("albedo_tex", tex)
			bm.set_shader_parameter("wells", wheel_info.size() if with_wheels else 0)
			bm.set_shader_parameter("well_a", well_a)
			bm.set_shader_parameter("well_top", well_top)
			if texs.has(t) and texs[t].on != null: tail.append([bm, texs[t].tex, texs[t].on])
			mats[t] = bm
		var verts := PackedVector3Array(); var uvs := PackedVector2Array(); var idx := PackedInt32Array()
		for p: Array in s.positions: verts.append(_mv(p))
		for u: Array in s.uvs: uvs.append(Vector2(u[0], u[1]))
		for i in s.triangles: idx.append(int(i))
		# the JSON's order has the right-handed normal (game axes) on the visible side; negating x mirrors it, so in
		# the Reloaded frame the visible side sees the triangle clockwise, Godot's front face
		var arr := []; arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = verts; arr[Mesh.ARRAY_TEX_UV] = uvs; arr[Mesh.ARRAY_INDEX] = idx
		body.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		body.surface_set_material(body.get_surface_count() - 1, mats[t])
	var bi := MeshInstance3D.new(); bi.mesh = body; bi.name = "body_mesh"; body_root.add_child(bi)

## A model vertex (units, game axes) in metres in the Reloaded frame (x negated).
func _mv(p: Array) -> Vector3:
	return Vector3(-float(p[0]), float(p[1]), float(p[2])) * unit

## Vertical ray from (x, y0, z) through the body triangles that are not steep (|n.y| > 0.25 of |n|, either
## vertex order): `up` the lowest hit above y0 (INF if none), else the highest hit below y0 (-INF if none).
static func _ray(tris: PackedVector3Array, x: float, z: float, y0: float, up: bool, steep := 0.25) -> float:
	var best := INF if up else -INF
	for i in range(0, tris.size(), 3):
		var a := tris[i]; var b := tris[i + 1]; var c := tris[i + 2]
		var n := (b - a).cross(c - a)
		if absf(n.y) < steep * n.length() or n.y == 0.0: continue
		# barycentric in the x-z plane
		var d := (b.x - a.x) * (c.z - a.z) - (c.x - a.x) * (b.z - a.z)
		var u := ((x - a.x) * (c.z - a.z) - (c.x - a.x) * (z - a.z)) / d
		var v := ((b.x - a.x) * (z - a.z) - (x - a.x) * (b.z - a.z)) / d
		if u < 0.0 or v < 0.0 or u + v > 1.0: continue
		var y := a.y + u * (b.y - a.y) + v * (c.y - a.y)
		if up and y > y0 and y < best: best = y
		elif not up and y < y0 and y > best: best = y
	return best

## The colour of the tyre picture's outer ring (the rubber): mean of the opaque pixels between 80 and 95 % of the
## half size.
static func _rubber(tex: Variant) -> Color:
	if tex == null: return Color(0.08, 0.08, 0.08)
	var img: Image = (tex as Texture2D).get_image()
	if img.is_compressed(): img.decompress()
	var w := img.get_width(); var h := img.get_height()
	var acc := Color(0, 0, 0); var n := 0
	for y in h:
		for x in w:
			var e := Vector2((x + 0.5 - w * 0.5) / (w * 0.5), (y + 0.5 - h * 0.5) / (h * 0.5)).length()
			var c := img.get_pixel(x, y)
			if e > 0.8 and e < 0.95 and c.a > 0.5: acc += c; n += 1
	return Color(acc.r / n, acc.g / n, acc.b / n) if n > 0 else Color(0.08, 0.08, 0.08)

## Appends a triangle so that its front face (clockwise in Godot) looks along `n`.
static func _tri(v: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
	if (b - a).cross(c - a).dot(n) < 0.0: v.append_array([a, b, c])
	else: v.append_array([a, c, b])

## The 3D tyre in the spin node's frame (origin on the axle at the steering pivot, `piv_in` inboard of the outer
## face): outer and inner disc and the tread, TYRE_SEGMENTS around. The discs take the tyre quad's (y, z) -> uv
## mapping (`q` = its positions and uvs), so the outer face shows the picture as the quad did.
func _tyre_mesh(q: Array, centre: Vector3, sx: float, piv_in: float, w: float, r: float) -> ArrayMesh:
	# affine (y, z) -> uv from three corners of the quad
	var ua := Vector3(0, 0, 0.5 / r); var va := Vector3(-0.5 / r, 0, 0); var uo := 0.5; var vo := 0.5
	if q.size() == 2 and (q[0] as Array).size() >= 3:
		var p := []; var t := []
		for i in 3:
			var m := _mv(q[0][i]) - centre; p.append(Vector2(m.y, m.z)); t.append(Vector2(q[1][i][0], q[1][i][1]))
		var e1: Vector2 = p[1] - p[0]; var e2: Vector2 = p[2] - p[0]
		var det := e1.x * e2.y - e2.x * e1.y
		if absf(det) > 1e-9:
			var t1: Vector2 = t[1] - t[0]; var t2: Vector2 = t[2] - t[0]
			# uv = t0 + M (pos - p0), M from [e1 e2] -> [t1 t2]
			var m00 := (t1.x * e2.y - t2.x * e1.y) / det; var m01 := (t2.x * e1.x - t1.x * e2.x) / det
			var m10 := (t1.y * e2.y - t2.y * e1.y) / det; var m11 := (t2.y * e1.x - t1.y * e2.x) / det
			var p0: Vector2 = p[0]; var t0: Vector2 = t[0]
			ua = Vector3(m00, 0, m01); va = Vector3(m10, 0, m11)   # x = dy coefficient, z = dz coefficient
			uo = t0.x - m00 * p0.x - m01 * p0.y; vo = t0.y - m10 * p0.x - m11 * p0.y
	var xo := sx * piv_in; var xi := sx * (piv_in - w)
	var pos := PackedVector3Array(); var nor := PackedVector3Array(); var uv := PackedVector2Array()
	var col := PackedColorArray()
	var n := TYRE_SEGMENTS
	for face in 2:
		var x := xo if face == 0 else xi
		var fn := Vector3(sx if face == 0 else -sx, 0, 0)
		var cc := Color(0.0 if face == 0 else 0.5, 0, 0)
		for i in n:
			var a0 := TAU * i / n; var a1 := TAU * (i + 1) / n
			var c0 := Vector3(x, 0, 0)
			var p0 := Vector3(x, r * sin(a0), r * cos(a0)); var p1 := Vector3(x, r * sin(a1), r * cos(a1))
			var tri := PackedVector3Array(); _tri(tri, c0, p0, p1, fn)
			for v in tri:
				pos.append(v); nor.append(fn); col.append(cc)
				uv.append(Vector2(ua.x * v.y + ua.z * v.z + uo, va.x * v.y + va.z * v.z + vo))
	for i in n:
		var a0 := TAU * i / n; var a1 := TAU * (i + 1) / n
		var n0 := Vector3(0, sin(a0), cos(a0)); var n1 := Vector3(0, sin(a1), cos(a1))
		var q00 := Vector3(xo, 0, 0) + n0 * r; var q01 := Vector3(xo, 0, 0) + n1 * r
		var q10 := Vector3(xi, 0, 0) + n0 * r; var q11 := Vector3(xi, 0, 0) + n1 * r
		var nm := (n0 + n1).normalized()
		var uvm := {q00: Vector2(float(i) / n, 0), q01: Vector2(float(i + 1) / n, 0),
				q10: Vector2(float(i) / n, 1), q11: Vector2(float(i + 1) / n, 1)}
		var nrm := {q00: n0, q01: n1, q10: n0, q11: n1}
		for tri3 in [[q00, q01, q11], [q00, q11, q10]]:
			var tri := PackedVector3Array(); _tri(tri, tri3[0], tri3[1], tri3[2], nm)
			for v in tri:
				pos.append(v); nor.append(nrm[v]); uv.append(uvm[v]); col.append(Color(1, 0, 0))
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = pos; arr[Mesh.ARRAY_NORMAL] = nor; arr[Mesh.ARRAY_TEX_UV] = uv; arr[Mesh.ARRAY_COLOR] = col
	var am := ArrayMesh.new(); am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return am

## The well's liner (model frame): roof along the arch profile `tops`, rear and front wall down to `y_bot` (rear,
## front), inner end at |x| = x_in; the faces look into the tube (open at the side and at the bottom). The outer edge
## follows the body's side (a horizontal ray per profile point, at most x_out), so no wall sticks out of a body
## that narrows towards the bottom (the Warrior's skirts).
static func _liner(tris: PackedVector3Array, sx: float, x_in: float, x_out: float, zc: float, arch: float,
		y_bot: Vector2, tops: PackedFloat32Array) -> PackedVector3Array:
	var v := PackedVector3Array()
	var m := tops.size()
	var xi := sx * x_in
	var prof: Array[Vector2] = []          # (z, y) around the profile, rear bottom -> roof -> front bottom
	const WALL_STEPS := 6
	for k in WALL_STEPS: prof.append(Vector2(zc - arch, lerpf(y_bot[0], tops[0], float(k) / WALL_STEPS)))
	for i in m: prof.append(Vector2(zc + arch * (-1.0 + 2.0 * i / (m - 1)), tops[i]))
	for k in range(1, WALL_STEPS + 1): prof.append(Vector2(zc + arch, lerpf(tops[m - 1], y_bot[1], float(k) / WALL_STEPS)))
	var xo := PackedFloat32Array()
	for q in prof:
		var side := _ray_x(tris, q.y, q.x, sx)
		xo.append(sx * clampf(side, x_in, x_out) if side > -INF else xi)
	var yb := (y_bot[0] + y_bot[1]) * 0.5
	var mid := Vector2(zc, (yb + tops[m >> 1]) * 0.5)
	for i in prof.size() - 1:
		var a := prof[i]; var b := prof[i + 1]
		var e := b - a
		if e.length() < 1e-5: continue
		var nin := Vector2(-e.y, e.x)        # a normal of the edge, turned towards the inside of the profile
		if nin.dot(mid - a) < 0.0: nin = -nin
		var n3 := Vector3(0, nin.y, nin.x)
		_tri(v, Vector3(xi, a.y, a.x), Vector3(xo[i], a.y, a.x), Vector3(xo[i + 1], b.y, b.x), n3)
		_tri(v, Vector3(xi, a.y, a.x), Vector3(xo[i + 1], b.y, b.x), Vector3(xi, b.y, b.x), n3)
		# inner end: a fan from the bottom centre, looking outwards
		_tri(v, Vector3(xi, yb, zc), Vector3(xi, a.y, a.x), Vector3(xi, b.y, b.x), Vector3(sx, 0, 0))
	return v

## The body's outermost side at (y, z) on the side `sx`: |x| of the farthest hit of a horizontal ray along x
## through the triangles that are not flat (|n.x| > 0.25 of |n|), -INF if none.
static func _ray_x(tris: PackedVector3Array, y: float, z: float, sx: float) -> float:
	var best := -INF
	for i in range(0, tris.size(), 3):
		var a := tris[i]; var b := tris[i + 1]; var c := tris[i + 2]
		var n := (b - a).cross(c - a)
		if absf(n.x) < 0.25 * n.length() or n.x == 0.0: continue
		var d := (b.y - a.y) * (c.z - a.z) - (c.y - a.y) * (b.z - a.z)
		var u := ((y - a.y) * (c.z - a.z) - (c.y - a.y) * (z - a.z)) / d
		var w := ((b.y - a.y) * (z - a.z) - (y - a.y) * (b.z - a.z)) / d
		if u < 0.0 or w < 0.0 or u + w > 1.0: continue
		var x := (a.x + u * (b.x - a.x) + w * (c.x - a.x)) * sx
		if x > best: best = x
	return best

static func _rgb(a: Array) -> Color:
	return Color8(int(a[0]), int(a[1]), int(a[2]))

## Per drawn frame: body lean, low-poly switch (by the camera), steering, wheel roll and brake lights from the
## car's state. Wheel speed: the road speed (+0x68) for free wheels, the engine's road speed (+0x6c, above it while
## the wheels spin) for the driven axle, 0 while the axle is locked (0x3f56c). In the air the wheels keep that speed.
func update(car: CarModel, dt: float, cam: Camera3D) -> void:
	# body lean (0x66dd9): the game draws the whole model, wheels included, with pitch + lean +0x369 and roll + 3/4
	# of lean +0x365 (the body shake is already in the parent's basis). Here that pose is the target of the
	# suspension spring, which tilts only the sprung part (SPRING_HZ). Game angles are the negated Reloaded ones.
	var u := CarModel.ANGLE_UNIT
	@warning_ignore("integer_division")
	var roll_lean := car.lean_roll - car.lean_roll / 4
	_landing(car, dt)
	_suspension(Vector2(car.lean_pitch / 65536.0 * u, -roll_lean / 65536.0 * u), dt)
	var lp := (cam.global_transform.affine_inverse() * global_position) if cam else Vector3.ZERO
	low_poly = low != null and not police and -lp.z > LOD_DEPTH
	high.visible = not low_poly
	if low != null: low.visible = low_poly
	var lit := car.brake_pos > tail_pedal
	if lit != brake_lit:
		brake_lit = lit
		for t: Array in tail: (t[0] as ShaderMaterial).set_shader_parameter("albedo_tex", t[2] if lit else t[1])
	if low_poly: return                  # the game skips the tyre pictures and morphs too (0x668c8)
	var turn_f := deg_to_rad(clampf(car.steer_eff * 360.0 / 256.0, -STEER_MAX_DEG, STEER_MAX_DEG))   # front axle angle, positive = left, drawn at most 35°
	var fd := float(car.p.get("front_drive", 0.0))
	for k in wheels:
		var w: Dictionary = wheels[k]
		var front: bool = w.front
		var driven := fd > 0.0 if front else fd < 1.0
		var locked := car.on_ground and (car.locked_f if front else car.locked_r)
		var v := 0.0 if locked else (car.v_engine if driven else car.v_long)
		var da := v / float(w.radius) * dt
		w.angle = fposmod(float(w.angle) + da, TAU)
		(w.spin as Node3D).rotation.x = w.angle          # +x = left: positive turns the top forward
		var deg := rad_to_deg(absf(da))
		var mat := w.mat as ShaderMaterial
		mat.set_shader_parameter("blur", smoothstep(WHEEL_BLUR_FROM_DEG, WHEEL_BLUR_FULL_DEG, deg))
		(w.pivot as Node3D).rotation.y = turn_f if front else 0.0

## The sprung part's rotation for the spring angles `a` (x pitch about +x, y roll about +z, as drawn).
static func _lean_basis(a: Vector2) -> Basis:
	return Basis(Vector3.RIGHT, a.x) * Basis(Vector3.BACK, a.y)

## The speed that gives an underdamped spring (frequency `hz`, damping `zeta`) at rest a first swing of `peak`.
static func _kick(peak: float, hz: float, zeta: float) -> float:
	var w := TAU * hz; var a := zeta * w; var wd := w * sqrt(1.0 - zeta * zeta)
	return peak * w * exp(a * atan2(wd, a) / wd)

## The exact step over `dt` of x'' = w² (target - x) - 2 zeta w x' (target held), per component; returns [x, v].
static func _spring_step(x0: Variant, v0: Variant, target: Variant, hz: float, zeta: float, dt: float) -> Array:
	var w := TAU * hz; var a := zeta * w; var wd := w * sqrt(1.0 - zeta * zeta)
	var e := exp(-a * dt); var c := cos(wd * dt); var s := sin(wd * dt)
	var x: Variant = x0 - target; var v: Variant = v0
	var b: Variant = (v + x * a) / wd               # x(t) = e^-at (x0 cos wd t + b sin wd t)
	return [target + (x * c + b * s) * e, ((b * wd - x * a) * c - (x * wd + b * a) * s) * e]

## One drawn frame of the heave (see HEAVE_HZ): droop target in the air, the wheels never below the road, the
## landing kick from the descent speed and the pitch kick from the game's landing snap. Clamped in _suspension().
func _landing(car: CarModel, dt: float) -> void:
	if dt <= 0.0: return
	var cl := car.render_clearance()
	var air := cl > AIR_EPS; var was_air := clear_prev > AIR_EPS
	var r := _spring_step(heave.x, heave.y, DROOP_MAX if air else 0.0, HEAVE_HZ, HEAVE_ZETA, dt)
	heave = Vector2(r[0], r[1])
	var rate := (cl - clear_prev) / dt
	if air or was_air:
		if heave.x > cl: heave = Vector2(cl, minf(heave.y, rate))    # the tyres on the road, the body comes down
		if was_air and not air:
			land_speed = maxf(maxf(fall_rate, -rate), 0.0)
			heave.y = -_kick(LAND_COMPRESS * land_speed, HEAVE_HZ, HEAVE_ZETA)
	fall_rate = maxf(fall_rate, -rate) if air and rate < 0.0 else 0.0     # the fastest descent since the apex
	clear_prev = cl
	# the game snaps pitch to the road on a landing after more than 10 ticks (air_ticks -2): kick the pitch spring
	if car.air_ticks > 0: air_pitch = car.pitch
	elif car.air_ticks < 0 and not is_nan(air_pitch):
		spring[1].x += _kick(LAND_PITCH * (car.pitch - air_pitch), SPRING_HZ, SPRING_ZETA)
		air_pitch = NAN
	elif car.air_ticks == 0: air_pitch = NAN

## One drawn frame of the suspension: the pitch/roll spring (_spring_step) towards the game's lean, its travel limit
## (see SPRING_HZ), the heave clamped to the travel the pose leaves (see HEAVE_HZ), then the pose of the sprung part,
## the wheels (droop) and the low-poly model.
func _suspension(target: Vector2, dt: float) -> void:
	var r := _spring_step(spring[0], spring[1], target, SPRING_HZ, SPRING_ZETA, dt)
	spring[0] = r[0]; spring[1] = r[1]
	# travel limit: scale the pose back until no wheel's body point leaves its travel
	var ang: Vector2 = spring[0]
	var bs := _lean_basis(ang)
	var k := 1.0
	for t: Array in travel:
		var q: Vector3 = t[0]
		var dy := (sprung_pivot + bs * (q - sprung_pivot)).y - q.y
		if dy < -float(t[1]): k = minf(k, float(t[1]) / -dy)
		elif dy > float(t[2]): k = minf(k, float(t[2]) / dy)
	if k < 1.0:
		ang *= k; spring[0] = ang; spring[1] = Vector2.ZERO
		bs = _lean_basis(ang)
	# heave: what every wheel's travel leaves beside the pose (h = 0 always fits)
	var lo := -INF; var hi := INF
	for t: Array in travel:
		var q: Vector3 = t[0]
		var dy := (sprung_pivot + bs * (q - sprung_pivot)).y - q.y
		lo = maxf(lo, -float(t[1]) - dy); hi = minf(hi, float(t[2]) - dy)
	if travel.is_empty(): lo = 0.0; hi = 0.0
	if heave.x < lo or heave.x > hi:
		heave = Vector2(clampf(heave.x, minf(lo, 0.0), maxf(hi, 0.0)), 0.0)
	# the wheels hang below the body by the extension in the air (the body stays where the physics puts it); on the
	# road they stay on it and the body moves
	wheel_drop = clampf(heave.x, 0.0, clear_prev) if clear_prev > AIR_EPS else 0.0
	for key in wheels:
		var wh: Dictionary = wheels[key]
		(wh.pivot as Node3D).position.y = (wh.centre as Vector3).y - wheel_drop
	var tf := Transform3D(bs, sprung_pivot - bs * sprung_pivot)
	if sprung != null: sprung.transform = tf.translated(Vector3(0, RIDE_LIFT + heave.x - wheel_drop, 0))
	if low != null: low.transform = tf

## Puts the suspension at rest (after a reset of the car).
func reset_suspension() -> void:
	spring = [Vector2.ZERO, Vector2.ZERO]
	heave = Vector2.ZERO; clear_prev = 0.0; fall_rate = 0.0; air_pitch = NAN; wheel_drop = 0.0; land_speed = 0.0
