## The road traffic's rolling 3D wheels (traffic.gd): CarMesh's 3D tyres, arches and wells on the 12 traffic models.
##
## The traffic models have no wheel parts: the wheels are painted into the side picture, behind them stand flat strips
## along and across the car with the tyres' dark outline (STRIPS). prepare() gives CarMesh what the racers' models bring
## along: four wheels (WHEELS, measured on the side picture) and a tyre picture, the rim cut out of the side picture on a
## sidewall in the painted tyre's colours; its turning blur is the same picture averaged around the axle. CarMesh then builds
## tyres, arches and wells as for a racer (the painted wheel goes with the arch cut-out), the strips are not drawn.
##
## Cost: the four wheels of a car are one mesh (merge), the cars of a model share it and its material; the turn, the
## steering and the blur are one instance uniform per car (wheel_st), turned in the vertex shader (ROLL_GLSL), set only
## within ROLL_DIST of the camera and when it changed.
##
## State (tick, per physics tick, no renderer needed): the metres the car has rolled (TrafficCar.roll += world speed x
## dt), so a wheel's angle is metres / radius; standing cars and wrecks do not roll (as a racer's wreck). The front wheels
## take the angle the car's drawn path needs (bends, lane changes): atan(wheelbase x heading change / metres).
class_name TrafficWheels
extends RefCounted

## Per model, front and rear: z, y of the painted rim's centre, the rim's radius and the tyre's, in model units (1/128 m;
## z = forward from the car's origin, y = above the road). Measured by eye on the side picture drawn to scale. The
## pictures cut the tyres off at the road: the wheel's centre is at the tyre's radius above the road, the rim moves there.
const WHEELS := {
	"AXXESS": [157.0, 29.5, 24.0, 34.0, -155.0, 27.0, 24.0, 34.0],
	"BMW": [157.5, 32.0, 24.0, 33.0, -144.0, 30.0, 23.5, 33.0],
	"CRX": [136.0, 33.0, 25.5, 36.0, -155.0, 31.5, 25.0, 36.0],
	"JEEP": [175.0, 33.0, 25.0, 40.0, -119.0, 34.0, 25.0, 40.0],
	"JETTA": [208.0, 31.5, 29.5, 36.0, -138.5, 34.0, 29.0, 36.0],
	"LEMANS": [264.0, 30.0, 25.5, 34.0, -110.0, 25.0, 25.5, 34.0],
	"PICKUP": [319.0, 37.0, 35.0, 44.0, -183.0, 42.0, 34.0, 44.0],
	"PROBE": [166.0, 32.0, 29.5, 36.0, -166.5, 32.0, 29.0, 36.0],
	"RODEO": [247.5, 54.0, 33.0, 55.0, -187.5, 50.0, 36.0, 55.0],
	"SUNBIRD": [161.0, 37.5, 25.0, 40.0, -205.0, 36.0, 25.0, 40.0],
	"VANDURA": [245.0, 35.5, 27.0, 41.0, -166.0, 34.0, 29.0, 41.0],
	"WAGON": [191.5, 33.0, 26.5, 38.0, -162.5, 33.0, 26.0, 38.0],
}
const WIDTH := {"JEEP": 0.22, "LEMANS": 0.21, "PICKUP": 0.235, "RODEO": 0.235, "VANDURA": 0.22}   # m, tyre section
const WIDTH_DEFAULT := 0.19
const SINK := 1.0                  # units the tyres reach below the road (the racers' models: 3)
const INSET := 1.5                 # units the wheel's outer face sits inboard of the body side
const STRIPS := ["tire", "whls", "tir2", "shad"]   # the textures of the flat tyre strips
const UNDER := STRIPS + ["bott", "BTM1"]           # ... and of the flat underside: no fender above a wheel (the arch's rays)
const ROLL_DIST := 100.0           # m from the camera: farther wheels (a few pixels) keep their last angle
const STEER_V := 1.0               # m/s (world): slower, the front wheels keep their angle
const STEER_RATE := 5.0            # 1/s: how fast they follow the path
const PIC := 64                    # px: the tyre picture of one axle (front and rear side by side)
const WALL_MAX := 0.32             # brightest sidewall (sRGB, mean of the channels): some photos show the tyres washed out
const TRIM := 14.0                 # units beside the arch cut-out in which the painted tyre's leftovers are removed
const RINGS := 8                   # the sidewall's colour steps from the rim to the tread

static var own := {}               # own models drawn instead (TrafficGlb): model -> [front z, radius, rear z, radius], m

const ROLL_GLSL := """
instance uniform vec4 wheel_st = vec4(0.0);    // the turn of the front / rear wheels, steering (rad, + = left), blur
varying flat float blur;
// p: the wheel's pivot (model frame), w = 1 front; the roll about x (+ = the top goes forward), then the steering about y
void roll_wheel(inout vec3 v, inout vec3 n, vec4 p) {
	float a = p.w > 0.5 ? wheel_st.x : wheel_st.y;
	float s = p.w > 0.5 ? wheel_st.z : 0.0;
	mat3 rx = mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, cos(a), sin(a)), vec3(0.0, -sin(a), cos(a)));
	mat3 ry = mat3(vec3(cos(s), 0.0, -sin(s)), vec3(0.0, 1.0, 0.0), vec3(sin(s), 0.0, cos(s)));
	mat3 m = ry * rx;
	v = p.xyz + m * (v - p.xyz);
	n = m * n;
}
"""

## One of CarMesh's tyre shaders with the wheels turned by wheel_st.
static func shader_code(code: String) -> String:
	assert(code.count("uniform float blur = 0.0;") == 1 and code.count("void fragment() {") == 1, "shader_code does not fit the tyre shader")
	code = code.replace("uniform float blur = 0.0;", ROLL_GLSL)
	if not code.contains("void vertex()"): code = code.replace("void fragment() {", "void vertex() {\n}\nvoid fragment() {")
	return code.replace("void vertex() {", "void vertex() {\n\troll_wheel(VERTEX, NORMAL, CUSTOM0);\n\tblur = wheel_st.w;")

## One of CarMesh's body shaders with the picture read before the arch cut-out's discard: after it the mip level is undefined at
## the cut's edge, and where the side picture is transparent (below the sill) the cut showed as a hairline.
static func body_code(code: String) -> String:
	var read := "\tvec4 c = texture(albedo_tex, UV);\n"
	var cut := "\tfor (int i = 0; i < wells; i++) {\n"
	assert(code.count(read) == 1 and code.count(cut) == 1, "body_code does not fit the body shader")
	return code.replace(read, "").replace(cut, read + cut)

# --- building (CarMesh._build_model) ---

## The four wheels of traffic model `car` put into its JSON model `mdl` ("wheels", as the racers' export has them), and
## {side: the side picture's texture without the painted tyres' leftovers, still, blur: the tyre pictures, rubber: the tread's colour (linear), quads: the wheels' picture mapping, width: m}.
## {} for every other car.
static func prepare(mdl: Dictionary, car: String, dir: String) -> Dictionary:
	if not WHEELS.has(car): return {}
	var side := Image.load_from_file(ProjectSettings.globalize_path("%s/side.png" % dir))
	if side == null or side.is_empty(): return {}
	var w: Array = WHEELS[car]
	# the side picture's triangles: game x -> (z, y) corners and uvs
	var tri := []
	for s: Dictionary in mdl.submeshes:
		if str(s.texture) != "side": continue
		for i in range(0, s.triangles.size(), 3):
			var t := []
			for j in 3:
				var k := int(s.triangles[i + j]); var p: Array = s.positions[k]; var u: Array = s.uvs[k]
				t.append([Vector3(p[0], p[1], p[2]), Vector2(u[0], u[1])])
			tri.append(t)
	var atlas := [Image.create(PIC * 2, PIC, false, Image.FORMAT_RGBA8), Image.create(PIC * 2, PIC, false, Image.FORMAT_RGBA8)]
	var info := {}; var quads := {}; var rubber := Vector3.ZERO
	for e in 2:
		var z: float = w[e * 4]; var y: float = w[e * 4 + 1]; var rim: float = w[e * 4 + 2]; var r: float = w[e * 4 + 3]
		# the side picture's mapping around the rim: the centre, texels per unit along and up
		var h := rim * 0.8; var size := Vector2(side.get_size())
		var pts := []
		for q: Vector2 in [Vector2(h, 0), Vector2(-h, 0), Vector2(0, h), Vector2(0, -h)]:
			var s := _side(tri, z + q.x, y + q.y, 1.0)
			if s.is_empty(): return {}
			pts.append((s[1] as Vector2) * size)
		var o: Vector2 = (pts[0] + pts[1] + pts[2] + pts[3]) * 0.25
		var mz: Vector2 = (pts[0] - pts[1]) / (2.0 * h); var my: Vector2 = (pts[2] - pts[3]) / (2.0 * h)
		rubber += _picture(atlas, e * PIC, side, o, mz, my, rim, r) * 0.5
		_trim(side, o.x, mz.x, r + CarMesh.ARCH_MARGIN * 128.0)
		for sx: float in [1.0, -1.0]:
			var hit := _side(tri, z, r, sx)
			var x: float = hit[0] if not hit.is_empty() else sx * 100.0
			var key := ("f" if e == 0 else "r") + ("r" if sx > 0.0 else "l")      # game x: + = right
			info[key] = {"centre": [x - sx * INSET, r - SINK, z], "radius": r, "roll_radius": r, "body_gap": INSET}
			var ps := []; var us := []
			for q: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1)]:        # along the car, up
				ps.append([x - sx * INSET, r - SINK + q.y * r, z + q.x * r])
				us.append([(e + 0.5 + q.x * 0.5) * 0.5, 0.5 - q.y * 0.5])
			quads[key] = [ps, us]
	mdl["wheels"] = info
	var tex := []
	side.generate_mipmaps()
	for img: Image in atlas: img.generate_mipmaps(); tex.append(ImageTexture.create_from_image(img))
	return {"side": ImageTexture.create_from_image(side), "still": tex[0], "blur": tex[1], "rubber": Color(rubber.x, rubber.y, rubber.z).srgb_to_linear(), "quads": quads,
		"width": float(WIDTH.get(car, WIDTH_DEFAULT))}

## The body side at (z, y) on the side of game x `sx`: [x, uv], [] where the side picture has no triangle.
static func _side(tri: Array, z: float, y: float, sx: float) -> Array:
	var best := []
	for t: Array in tri:
		var a: Vector3 = t[0][0]; var b: Vector3 = t[1][0]; var c: Vector3 = t[2][0]
		var d := (b.z - a.z) * (c.y - a.y) - (c.z - a.z) * (b.y - a.y)
		if absf(d) < 1.0: continue
		var u := ((z - a.z) * (c.y - a.y) - (c.z - a.z) * (y - a.y)) / d
		var v := ((b.z - a.z) * (y - a.y) - (z - a.z) * (b.y - a.y)) / d
		if u < -0.001 or v < -0.001 or u + v > 1.001: continue
		var x := a.x + u * (b.x - a.x) + v * (c.x - a.x)
		if x * sx <= 0.0 or (not best.is_empty() and absf(x) <= absf(best[0])): continue
		var ta: Vector2 = t[0][1]; var tb: Vector2 = t[1][1]; var tc: Vector2 = t[2][1]
		best = [x, ta + u * (tb - ta) + v * (tc - ta)]
	return best

## The tyre picture of one axle into both `atlas` pictures (standing, blurred) from pixel column `at` on: the side
## picture's rim (centre `o`, `mz` / `my` texels per unit along / up), around it the sidewall, per ring the mean of the painted tyre beside the rim (its
## top lies in the arch's shadow, its bottom is cut off). Returns the sidewall's mean colour (sRGB).
static func _picture(atlas: Array, at: int, side: Image, o: Vector2, mz: Vector2, my: Vector2, rim: float, r: float) -> Vector3:
	var ring: Array[Vector3] = []; var mean := Vector3.ZERO
	for i in RINGS:
		var rr := lerpf(rim + 1.5, r * 0.95, float(i) / (RINGS - 1))
		var sum := Vector4.ZERO
		for k in 24:
			var a := deg_to_rad(-30.0 + 60.0 * (k % 12) / 11.0) + (PI if k >= 12 else 0.0)
			sum += _texel(side, o + mz * (rr * cos(a)) + my * (rr * sin(a)))
		ring.append(Vector3(sum.x, sum.y, sum.z) / sum.w if sum.w > 0.0 else (ring[-1] if i > 0 else Vector3(0.1, 0.1, 0.1)))
		ring[-1] *= minf(WALL_MAX * 3.0 / maxf(ring[-1].x + ring[-1].y + ring[-1].z, 0.01), 1.0)
		mean += ring[-1] / RINGS
	var px := 2.0 * r / PIC
	var acc: Array[Vector4] = []; acc.resize(PIC); acc.fill(Vector4.ZERO)      # per radius (pixels): the turning picture's mean
	for pass_ in 2:
		for j in PIC:
			for i in PIC:
				var q := Vector2((i + 0.5) * px - r, r - (j + 0.5) * px)
				var d := q.length()
				var b := d / px
				var c: Vector3
				if pass_ == 0:
					var wall := ring[clampi(roundi((d - rim - 1.5) / maxf(r * 0.95 - rim - 1.5, 0.1) * (RINGS - 1)), 0, RINGS - 1)]
					var k := clampf((rim - d) / px + 0.5, 0.0, 1.0)
					c = wall
					if k > 0.0:
						var t := _texel(side, o + mz * q.x + my * q.y)
						if t.w > 0.0: c = wall.lerp(Vector3(t.x, t.y, t.z) / t.w, k)
					acc[int(b)] += Vector4(c.x, c.y, c.z, 1.0)
				else:
					var m0 := acc[int(maxf(b - 0.5, 0.0))]; var m1 := acc[mini(int(b + 0.5), PIC - 1)]
					if m1.w == 0.0: m1 = m0
					var m := (m0 / m0.w).lerp(m1 / m1.w, fposmod(b - 0.5, 1.0))
					c = Vector3(m.x, m.y, m.z)
				(atlas[pass_] as Image).set_pixel(at + i, j, Color(c.x, c.y, c.z))
	return mean

## Clears what the arch cut-out (half length `arch` units around column `ox`, `mx` columns per unit) leaves of the painted
## tyre: beside it, up to TRIM units, everything below the sill, i.e. below the lowest opaque texel at TRIM.
static func _trim(side: Image, ox: float, mx: float, arch: float) -> void:
	for s: float in [-1.0, 1.0]:
		var ref := int(ox + s * mx * (arch + TRIM)); var from := int(ox + s * mx * (arch - 2.0))
		if ref < 0 or ref >= side.get_width(): continue
		var sill := side.get_height() - 1
		while sill > 0 and side.get_pixel(ref, sill).a < 0.5: sill -= 1
		for x in range(mini(from, ref), maxi(from, ref) + 1):
			for y in range(sill + 1, side.get_height()): side.set_pixel(x, y, Color(side.get_pixel(x, y), 0.0))

## The picture at `p` (texels), bilinear over its opaque texels: colour x weight, weight.
static func _texel(img: Image, p: Vector2) -> Vector4:
	var f := p - Vector2(0.5, 0.5); var i := Vector2i(f.floor()); var t := f - Vector2(i)
	var out := Vector4.ZERO
	for dy in 2:
		for dx in 2:
			var c := img.get_pixel(clampi(i.x + dx, 0, img.get_width() - 1), clampi(i.y + dy, 0, img.get_height() - 1))
			var k := (t.x if dx == 1 else 1.0 - t.x) * (t.y if dy == 1 else 1.0 - t.y)
			if c.a > 0.5: out += Vector4(c.r, c.g, c.b, 1.0) * k
	return out

## CarMesh's four wheel nodes as one mesh "wheels_mesh" in the model frame (CUSTOM0: the wheel's pivot, front or rear).
static func merge(m: CarMesh) -> void:
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	var pos := PackedVector3Array(); var nor := PackedVector3Array(); var uv := PackedVector2Array(); var col := PackedColorArray()
	var piv := PackedFloat32Array(); var mat: Material = null
	for k: String in m.wheels:
		var w: Dictionary = m.wheels[k]
		var p := (w.pivot as Node3D).position
		var a := ((w.spin as Node3D).get_child(0) as MeshInstance3D).mesh.surface_get_arrays(0)
		for v: Vector3 in a[Mesh.ARRAY_VERTEX]:
			pos.append(p + v); piv.append_array([p.x, p.y, p.z, 1.0 if w.front else 0.0])
		nor.append_array(a[Mesh.ARRAY_NORMAL]); uv.append_array(a[Mesh.ARRAY_TEX_UV]); col.append_array(a[Mesh.ARRAY_COLOR])
		if mat == null: mat = w.mat
		else: m.look = m.look.filter(func(l: Array) -> bool: return l[0] != w.mat)
		m.high.remove_child(w.pivot); (w.pivot as Node3D).free()
		w.erase("pivot"); w.erase("spin"); w.mat = mat
	arr[Mesh.ARRAY_VERTEX] = pos; arr[Mesh.ARRAY_NORMAL] = nor; arr[Mesh.ARRAY_TEX_UV] = uv; arr[Mesh.ARRAY_COLOR] = col
	arr[Mesh.ARRAY_CUSTOM0] = piv
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	am.surface_set_material(0, mat)
	var mi := MeshInstance3D.new(); mi.name = "wheels_mesh"; mi.mesh = am; mi.layers = CarMesh.CAR_LAYER
	m.high.add_child(mi)

# --- rolling ---

## The drawn wheels of `model`: [front z, radius, rear z, radius] in metres, empty for other cars.
static func dims(model: String) -> PackedFloat32Array:
	if own.has(model): return own[model]
	if not WHEELS.has(model): return PackedFloat32Array()
	var w: Array = WHEELS[model]
	return PackedFloat32Array([w[0] / 128.0, w[3] / 128.0, w[4] / 128.0, w[7] / 128.0])

## One physics tick of `c`, after its move (or its wreck's): the metres rolled and the front wheels' angle.
static func tick(c: TrafficCar, dt: float) -> void:
	c.roll_prev = c.roll; c.steer_prev = c.steer
	if c.state == TrafficCar.State.WRECK: c.steer = 0.0; return
	c.roll += c.v * dt
	if c.v < STEER_V: return
	var w := dims(c.model)
	if w.is_empty(): return
	var dh := wrapf(c.shell.heading - c.shell.prev_heading, -PI, PI) if c.shaken_t <= 0.0 else 0.0   # (a hit's yaw is no steering)
	var lim := deg_to_rad(CarMesh.STEER_MAX_DEG)
	c.steer += (clampf(atan((w[0] - w[2]) * dh / (c.v * dt)), -lim, lim) - c.steer) * minf(STEER_RATE * dt, 1.0)

## The wheels' state (wheel_st) at `k` (0 ... 1) between the last two ticks; `dt` the drawn frame's s (the blur, as the racers').
static func state(c: TrafficCar, k: float, dt: float) -> Vector4:
	var w := dims(c.model)
	if w.is_empty(): return Vector4.ZERO
	var m := lerpf(c.roll_prev, c.roll, k)
	var rf := w[1]; var rr := w[3]
	return Vector4(fposmod(m / rf, TAU), fposmod(m / rr, TAU), lerpf(c.steer_prev, c.steer, k),
			smoothstep(CarMesh.WHEEL_BLUR_FROM_DEG, CarMesh.WHEEL_BLUR_FULL_DEG, rad_to_deg(c.v / rf * dt)))

## The drawn car's wheels for this frame; `eye` the camera (NAN: none known).
static func draw(c: TrafficCar, k: float, dt: float, eye: Vector3) -> void:
	if not c.node.has_meta("wheels"): return
	if c.node.position.distance_squared_to(eye) > ROLL_DIST * ROLL_DIST: return
	var st := state(c, k, dt)
	if st == c.wheel_st: return
	c.wheel_st = st
	(c.node.get_meta("wheels") as MeshInstance3D).set_instance_shader_parameter("wheel_st", st)
