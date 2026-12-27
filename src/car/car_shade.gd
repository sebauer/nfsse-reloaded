## How much sun a car's surroundings get, 0 (shade) ... 1 (sun), for the car's own fill light and the surroundings' part
## of the "Metallic base" (CarMesh.shade_gain, docs/GRAPHICS.md "Light in the shade"). Reloaded only.
## A table per track, 4 places across the road (COLS) every half node (about 3 m), filled once from the sun shadows as
## Godot draws them: a strip along the road (WIN nodes a time) whose vertices are at the real places (so terrain, walls,
## bridges and the trees' alpha-tested shadow copies fall on it) is drawn unrolled into a tiny SubViewport, one pixel row
## per table row; its light() returns the sun's shadow factor alone. Read back without waiting
## (RenderingDevice.texture_get_data_async). BAKE_EVERY frames per window, the cars' windows first: a track takes about two
## seconds after loading, then nothing is rendered any more. It is made again when the sun moves.
## Without the cars' shadows: Godot lets only what the camera's layers show cast the sun's shadow in its picture, and the
## strip's camera does not see CarMesh.CAR_LAYER.
## Per car (step): the table's mean around the car, gaussian, SPREAD m wide and at speed the way of SPREAD_S seconds along
## the road, as much ahead as behind. So a shadow's edge is not late, and passing trees average out instead of pulsing.
## No table (--headless, Compatibility renderer, no track, window not there yet): 1, the light without this.
class_name CarShade
extends Node

const LAYER := 1 << 23              # render layer 24 (above the cameras' 20): the strip
const WIN := 32                     # nodes per window (about 190 m)
const ROWS := 2                     # table rows per node
const COLS := 4                     # places across the road ...
const HALF := 8.0                   # ... over this many m left and right of its middle
const PX := 64                      # the viewport's edge: WIN x ROWS rows
const PLACE_H := 0.4                # m above the road: where the light is asked for
const BAKE_EVERY := 2               # frames per window
const SPREAD := 6.0                 # m along the road (sigma) ...
const SPREAD_ACROSS := 4.0          # ... and across it
const SPREAD_S := 0.25              # s
const TAU_S := 0.08                 # s: low-pass on top, led by the same time (a crash changes the speed at once)
const JUMP := 15.0                  # m in one frame: the car was put somewhere else, no smoothing

const STRIP_SHADER := """
shader_type spatial;
render_mode cull_disabled, specular_disabled, ambient_light_disabled, fog_disabled;
void vertex() { POSITION = vec4(UV * 2.0 - 1.0, 0.99999, 1.0); }      // unrolled, in front of the scenery
void fragment() {
	ALBEDO = vec3(1.0, 0.0, 0.0);
	EMISSION = vec3(0.0, UV);        // which place this pixel is (checked when it is read)
}
void light() { if (LIGHT_IS_DIRECTIONAL) DIFFUSE_LIGHT += vec3(ATTENUATION); }
"""

var sun: DirectionalLight3D
var road: TrackRoad
var table := PackedFloat32Array()   # [row * COLS + column], left to right
var ready_win := PackedByteArray()  # per window: in the table
var fails := 0                      # pictures that did not show the strip as expected
var _vp: SubViewport
var _cam: Camera3D
var _strip: MeshInstance3D
var _rd: RenderingDevice
var _todo: Array[int] = []
var _ask := -1                      # the window drawn in this frame
var _gen := 0
var _wait := 0

func setup(s: DirectionalLight3D) -> void:
	sun = s
	if DisplayServer.get_name() == "headless": return
	_rd = RenderingServer.get_rendering_device()
	if _rd == null: return
	RenderingServer.frame_post_draw.connect(_request)
	_vp = SubViewport.new(); _vp.name = "car_shade"; _vp.size = Vector2i(PX, PX); _vp.use_hdr_2d = true
	_vp.positional_shadow_atlas_size = 0; _vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_vp)
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR; e.background_color = Color.BLACK
	e.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	e.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_strip = MeshInstance3D.new(); _strip.layers = LAYER; _strip.visible = false
	_strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_strip.gi_mode = GeometryInstance3D.GI_MODE_DISABLED; _strip.ignore_occlusion_culling = true
	var m := ShaderMaterial.new(); m.shader = Shader.new(); m.shader.code = STRIP_SHADER; _strip.material_override = m
	_vp.add_child(_strip)
	_cam = Camera3D.new(); _cam.projection = Camera3D.PROJECTION_ORTHOGONAL; _cam.near = 1.0
	_cam.cull_mask = LAYER | 1 | CarEnv.SUN_LAYER; _cam.environment = e
	_vp.add_child(_cam); _cam.current = true

## Everything again (the sun moved): the old values stay until the new ones are there.
func restart() -> void:
	_gen += 1; _todo.clear(); _ask = -1
	if road == null or _vp == null: return
	@warning_ignore("integer_division")
	for w in (road.count + WIN - 1) / WIN: _todo.append(w)

## Per drawn frame. `cars`: [CarMesh, CarModel] of every car. Nothing runs without a car that uses the value.
func update(dt: float, r: TrackRoad, cars: Array) -> void:
	if r != road:
		road = r
		table = PackedFloat32Array(); ready_win = PackedByteArray()
		if road != null:
			table.resize(road.count * ROWS * COLS); table.fill(1.0)
			@warning_ignore("integer_division")
			ready_win.resize((road.count + WIN - 1) / WIN)
		restart()
		for c: Array in cars: (c[0] as CarMesh).shade_at = Vector3.INF
	if _strip != null and _strip.visible and _ask < 0: _strip.visible = false
	var used := false
	for c: Array in cars:
		if (c[0] as CarMesh).shade_on():
			used = true; step(c[0], c[1], dt)
		(c[0] as CarMesh).set_shade()
	if used: _bake(cars)

func step(m: CarMesh, car: CarModel, dt: float) -> void:
	var p := m.global_position
	if road == null or road.count < 2:
		m.sun_share = 1.0; m.shade_at = Vector3.INF; return
	var win := _window(car.segment)
	if ready_win[win] == 0:
		m.sun_share = 1.0; m.shade_at = Vector3.INF; return
	var v := car.vel.length()
	var fwd := signf(car.v_long)
	var p2 := Vector2(p.x, p.z)
	var to := around(road.along_f(car.segment, p2) + fwd * v * TAU_S / _node_len(car.segment), road.lateral(car.segment, p2),
			sqrt(SPREAD * SPREAD + v * v * SPREAD_S * SPREAD_S) / _node_len(car.segment))
	var snap := m.shade_at.distance_to(p) > maxf(JUMP, v * dt * 2.0)     # also INF: no value yet
	m.sun_share = to if snap else lerpf(m.sun_share, to, 1.0 - exp(-dt / TAU_S))
	m.shade_at = p

## The table's mean around the fractional node `s`, `lat` m right of the road's middle; `sigma` along the road in nodes.
func around(s: float, lat: float, sigma: float) -> float:
	var wl := PackedFloat32Array(); wl.resize(COLS)
	for c in COLS:
		var d := (_col_lat(c) - clampf(lat, -HALF, HALF)) / SPREAD_ACROSS
		wl[c] = exp(-0.5 * d * d)
	var x := s * ROWS - 0.5; var sr := sigma * ROWS
	var n := road.count * ROWS
	var sum := 0.0; var ws := 0.0
	for k in range(int(ceil(x - 2.0 * sr)), int(floor(x + 2.0 * sr)) + 1):
		var j := posmod(k, n) if road.closed else clampi(k, 0, n - 1)
		var d := (k - x) / sr
		var w := exp(-0.5 * d * d)
		for c in COLS:
			sum += w * wl[c] * table[j * COLS + c]; ws += w * wl[c]
	return sum / ws if ws > 0.0 else 1.0

func done() -> bool: return _vp != null and _todo.is_empty() and _ask < 0 and not ready_win.has(0)

static func _col_lat(c: int) -> float: return (c + 0.5) / COLS * 2.0 * HALF - HALF

@warning_ignore("integer_division")
func _window(seg: int) -> int: return road.node(seg) / WIN

func _node_len(seg: int) -> float:
	return maxf(road.pos[road.node(seg)].distance_to(road.pos[road.node(seg + 1)]), 1.0)

## The place in the world that table coordinate (fractional node, m right of the middle) stands for, on the strip.
func place(node: float, lat: float) -> Vector3:
	var i := int(floor(node)); var u := node - i
	var a := road.node(i); var b := road.node(i + 1)
	return road.pos[a].lerp(road.pos[b], u) + road.right[a].lerp(road.right[b], u) * lat + Vector3.UP * PLACE_H

func _bake(cars: Array) -> void:
	if _vp == null or _todo.is_empty() or _ask >= 0 or not sun.is_inside_tree(): return
	_wait -= 1
	if _wait > 0: return
	_wait = BAKE_EVERY
	var w := -1
	for c: Array in cars:                       # where a car is, then the window ahead of it
		if w < 0 and (c[0] as CarMesh).shade_on():
			for q: int in [_window((c[1] as CarModel).segment), _window((c[1] as CarModel).segment + WIN)]:
				if w < 0 and q in _todo: w = q
	if w < 0: w = _todo[0]
	_todo.erase(w); _ask = w
	var v := PackedVector3Array(); var uv := PackedVector2Array(); var idx := PackedInt32Array()
	for i in WIN + 1:
		var node := mini(w * WIN + i, road.count - (0 if road.closed else 1))
		for side in 2:
			v.append(place(node, (side * 2 - 1) * HALF)); uv.append(Vector2(side, float(i) / WIN))
		if i < WIN: idx.append_array([i * 2, i * 2 + 1, i * 2 + 2, i * 2 + 1, i * 2 + 3, i * 2 + 2])
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v; arr[Mesh.ARRAY_TEX_UV] = uv; arr[Mesh.ARRAY_INDEX] = idx
	var n := PackedVector3Array(); n.resize(v.size()); n.fill(sun.global_transform.basis.z.normalized())
	arr[Mesh.ARRAY_NORMAL] = n
	var am := ArrayMesh.new(); am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_strip.mesh = am; _strip.visible = true
	var box := am.get_aabb()                    # the camera only sets what the shadow maps cover: from above, all of it
	_cam.size = maxf(box.size.x, box.size.z) + 4.0; _cam.far = box.size.y + 40.0
	_cam.global_transform = Transform3D(Basis(Vector3.RIGHT, Vector3.FORWARD, Vector3.UP), box.get_center() + Vector3.UP * (box.size.y * 0.5 + 20.0))
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE

## RenderingServer.frame_post_draw: ask for the picture (as Cockpit._probe_request: it arrives 2 frames later).
func _request() -> void:
	if _ask < 0: return
	var tex := RenderingServer.texture_get_rd_texture(_vp.get_texture().get_rid())
	if tex.is_valid(): _rd.texture_get_data_async(tex, 0, _data.bind(_gen, _ask))
	_ask = -1

func _data(data: PackedByteArray, gen: int, win: int) -> void:
	if gen != _gen or road == null: return
	if data.size() != PX * PX * 8: fails += 1; return        # RGBA half floats
	@warning_ignore("integer_division")
	var cw := PX / COLS
	for y in PX:
		var row := win * WIN * ROWS + y
		if row >= road.count * ROWS: break
		for c in COLS:
			var s := 0.0
			for k in 4:
				var o := (y * PX + c * cw + 2 + k * 4) * 8
				s += data.decode_half(o)
				if k == 0 and (absf(data.decode_half(o + 2) - (c * cw + 2.5) / PX) > 0.02 or absf(data.decode_half(o + 4) - (y + 0.5) / PX) > 0.02):
					fails += 1; return                       # not the strip: the window stays without a value
			table[row * COLS + c] = clampf(s * 0.25, 0.0, 1.0)
	ready_win[win] = 1
