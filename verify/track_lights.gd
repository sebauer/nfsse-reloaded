extends SceneTree
# Tunnel lights (track_lights.gd, lights/tunnels_<T>.json). Needs the track:
#   Godot --headless --path . -s res://verify/track_lights.gd -- --track=CY1 [--nolights]
#     1. Placement: the painted lamp of the first entry of every group lies on the track model's surface (distance
#        to the nearest triangle of the glb, raw position before the inset) and, straight above the road, below the
#        roof (ray up from the road: the first roof hit is at the lamp's height for ceiling lamps). Groups of hanging
#        prop bulbs ("prop": TR3's barn, slot 34), every lamp: it is the bulb drawn in its truss sprite (foot + 0.30 m
#        up, 0.04 m across), above the road centre, well below the roof, and its light hangs at least 1 m under the
#        truss crossbeam (sprite foot + 1.22 m) and at least 6 m above the road. TR7's truss lamps ("prop": 22),
#        every lamp: it is the lamp drawn in its truss sprite (the glb quad prop_<i> read at the lamp's texture u, v:
#        columns 45-52 / 141-148 of 194, rows 22-23 of 24), at least 2.5 m under the girder's lower edge (row 16), at
#        least 1 m from any track surface (props left out), the hall roof above the girder, the floor at least 20 m
#        below, the light at least 20 m above the node; per truss one lamp over the road (within the verges).
#     2. Drive: the car put on every node from 12 before the first lamp to 30 past the last (one node per 2 frames):
#        never more than POOL_SIZE lights with energy, no NaN in lights or car; lights on in the lamp stretch (off with
#        --nolights); after the lamps (TR6 mine from node 340) all lights fade out. Car reflections (car_lights, fed by
#        main.gd every frame): at most CAR_LIGHTS, finite, a size > 0, radiance within the class's radiance × "Light
#        strength"; reflected lights in the lamp stretch, none with --nolights or in TR6's dark mine. TR3: a bulb
#        lights the barn and the car reflects a bulb there. TR7: driven over the wrap (1010 ... 47 + 30); a truss light
#        shines in every frame in the hall (nodes 1022 ... 47) at full class energy (no OUTSIDE_GAIN), and the car
#        reflects a truss lamp.
#     Prints PASS / FAIL.
var main: Node
var f := 0
var fails := 0
var seg := 0
var seg_end := 0
var lit_frames := 0
var dark_from := -1          # lamp-less stretch: from this segment on (+ 30 frames) no light may shine
var dark_bad := 0
var dark_n := 0
var nolights := false
var done_place := false
var barn_lit := 0            # TR3: frames in the barn (494 ... 516) with a bulb light on
var barn_n := 0
const BULB_UP := 0.30        # m: the bulb's centre above the foot of its truss sprite (texture rows 74-80 of 82, 5 m)
const BULB_ACROSS := 0.04    # m along the right vector (texture column 72 of 144, 15 m)
const BEAM_LOW := 1.22       # m: the lower edge of the truss crossbeam above the sprite foot (texture row 61 of 82)
const TRUSS_U := [0.25258, 0.74742]   # TR7 slot 22: lamp centres, texture columns 45-52 and 141-148 of 194
const TRUSS_V := 23.0 / 24.0          # rows 22-23 of 24 (v 0 = top of the 10 m sprite)
const GIRDER_LOW := 3.33              # m: the girder's lower edge above the sprite foot (row 16 of 24)
var hall_lit := 0            # TR7: frames in the hall (1022 ... 47) with a truss light on
var hall_n := 0
var hall_max := 0.0          # highest truss light energy seen, over its fade-in weight
var refl_frames := 0         # frames in which the car reflected a light (TrackLights.refl_n > 0)
var barn_refl := 0           # TR3: barn frames with a reflected bulb
var hall_refl := 0           # TR7: hall frames with a reflected truss lamp

func _initialize() -> void:
	nolights = "--nolights" in OS.get_cmdline_user_args()
	var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
	main = sc.instantiate()
	root.add_child(main)

## The car's reflected lights of this frame (TrackLights.car_lights): count, finite, size, radiance bound.
func _check_refl(tl: TrackLights, s: int) -> void:
	if tl.refl_n > TrackLights.CAR_LIGHTS or tl.refl_n > CarMesh.LIGHT_MAX:
		_expect(false, "segment %d: %d reflected lights" % [s, tl.refl_n])
	var rmax := 0.0
	for c: Dictionary in TrackLights.CLASSES.values(): rmax = maxf(rmax, float(c.radiance))
	rmax *= TrackLights.strength * 1.001
	for k in tl.refl_n:
		var ps := tl.refl_ps[k]; var cl := tl.refl_cl[k]
		if not (ps.is_finite() and cl.is_finite()) or ps.w <= 0.0 or cl.x < 0.0 or cl.y < 0.0 or cl.z < 0.0 or maxf(cl.x, maxf(cl.y, cl.z)) > rmax:
			_expect(false, "segment %d: reflected light %d bad: %s %s" % [s, k, ps, cl])

## Whether the car reflects a lamp of class `cls` (told by its size) with radiance.
func _reflects(tl: TrackLights, cls: Dictionary) -> bool:
	for k in tl.refl_n:
		if is_equal_approx(tl.refl_ps[k].w, float(cls.size)) and tl.refl_cl[k].x + tl.refl_cl[k].y + tl.refl_cl[k].z > 0.0: return true
	return false

func _expect(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _closest_on_tri(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-12: return a
	n = n.normalized()
	var q := p - n * n.dot(p - a)
	var inside := (b - a).cross(q - a).dot(n) >= 0.0 and (c - b).cross(q - b).dot(n) >= 0.0 and (a - c).cross(q - c).dot(n) >= 0.0
	if inside: return q
	var best := Geometry3D.get_closest_point_to_segment(p, a, b)
	for e in [[b, c], [c, a]]:
		var x := Geometry3D.get_closest_point_to_segment(p, e[0], e[1])
		if x.distance_to(p) < best.distance_to(p): best = x
	return best

## Distance from `p` to the track model and the first hit of a ray straight up from `from` (`dir`: down instead).
## `no_props`: leave out the roadside props (prop_<i> and their children).
func _probe(p: Vector3, from: Vector3, no_props := false, dir := Vector3.UP) -> Vector2:
	var tr: Node3D = main.get("track_root")
	var dmin := INF; var up := INF
	for mi: MeshInstance3D in tr.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null: continue
		if no_props and (str(mi.name).begins_with("prop_") or str(mi.get_parent().name).begins_with("prop_")): continue
		var xf := mi.global_transform
		var box := xf * mi.mesh.get_aabb()
		if not box.grow(2.0).has_point(p) and not (from.x >= box.position.x - 1 and from.x <= box.end.x + 1 and from.z >= box.position.z - 1 and from.z <= box.end.z + 1): continue
		var fc := mi.mesh.get_faces()
		for i in range(0, fc.size(), 3):
			var a := xf * fc[i]; var b := xf * fc[i + 1]; var c := xf * fc[i + 2]
			dmin = minf(dmin, _closest_on_tri(p, a, b, c).distance_to(p))
			var hit: Variant = Geometry3D.ray_intersects_triangle(from, dir, a, b, c)
			if hit != null: up = minf(up, (hit as Vector3).distance_to(from))
	return Vector2(dmin, up)

func _placement(road: TrackRoad) -> void:
	var path := "res://lights/tunnels_%s.json" % road.track_name
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	for g: Dictionary in d.groups:
		if int(g.get("prop", -1)) == 22:
			_truss_lamps(road, g); continue
		if g.has("prop"):
			_bulbs(road, g); continue
		var e: Array = g.lamps[0]
		var n := int(e[0])
		var p := Vector3(-float(e[1]), float(e[2]), float(e[3]))
		# the road point below the lamp: its lateral offset from the node along the right vector, at road height
		var lat := (p - road.pos[n]).dot(road.right[n])
		var lat_road := clampf(lat, -road.verge_l[n], road.verge_r[n])
		var foot := road.pos[n] + road.right[n] * lat_road + Vector3.UP * 0.5
		var r := _probe(p, foot)
		print("%s %s node %d: lateral %.2f, %.2f m above the node; nearest surface %.3f m; roof above the road at %.2f m" % [
			road.track_name, g.label, n, lat, p.y - road.pos[n].y, r.x, r.y + 0.5])
		_expect(r.x < 0.25, "%s %s: painted lamp on the model surface (%.3f m)" % [road.track_name, g.label, r.x])

## Hanging bulbs of roadside props: every lamp against its sprite, the road and the roof.
func _bulbs(road: TrackRoad, g: Dictionary) -> void:
	var tl: TrackLights = main.get("track_lights")
	for e: Array in g.lamps:
		var n := int(e[0])
		var p := Vector3(-float(e[1]), float(e[2]), float(e[3]))
		var foot := Vector3.INF
		for i: int in road.props_at.get(n, PackedInt32Array()):
			if road.prop_type[i] == 4 and road.prop_size[i].is_equal_approx(Vector2(15, 5)): foot = road.prop_pos[i]
		if not foot.is_finite():
			_expect(false, "%s %s node %d: no truss sprite (15 x 5 m) at this node" % [road.track_name, g.label, n]); continue
		var drawn := foot + road.right[n] * BULB_ACROSS + Vector3.UP * BULB_UP
		var centre := (road.verge_r[n] - road.verge_l[n]) * 0.5
		var lat := (p - road.pos[n]).dot(road.right[n])
		var on_road := road.pos[n] + road.right[n] * lat + Vector3.UP * 0.5
		var roof := _probe(p, on_road).y + 0.5
		var h := p.y - road.pos[n].y
		var light := Vector3.INF
		for li in range(tl.node_first[n], tl.node_first[n + 1]):
			if tl.lamp_pos[li].distance_to(p) < 1.0: light = tl.lamp_pos[li]
		var below_beam := foot.y + BEAM_LOW - light.y
		print("%s %s node %d: %.3f m from the drawn bulb, lateral %.2f (road centre %.2f), %.2f m above the node, roof %.2f m; light %.2f m under the crossbeam, %.2f m above the node" % [
			road.track_name, g.label, n, p.distance_to(drawn), lat, centre, h, roof, below_beam, light.y - road.pos[n].y])
		_expect(p.distance_to(drawn) < 0.05 and absf(lat - centre) < 0.6 and h > 6.0 and roof - h > 2.0
				and below_beam >= 1.0 and light.y - road.pos[n].y >= 6.0,
				"%s %s node %d: bulb in its truss above the road centre, light under the beam" % [road.track_name, g.label, n])

## TR7's truss lamps (slot 22): every lamp against the lamp drawn in its sprite quad, the girder, the hall.
func _truss_lamps(road: TrackRoad, g: Dictionary) -> void:
	var tl: TrackLights = main.get("track_lights")
	var tr: Node3D = main.get("track_root")
	var over_road := {}
	for e: Array in g.lamps:
		var n := int(e[0])
		var p := Vector3(-float(e[1]), float(e[2]), float(e[3]))
		var pi := -1
		for i: int in road.props_at.get(n, PackedInt32Array()):
			if road.prop_type[i] == 4 and road.prop_size[i].is_equal_approx(Vector2(100, 10)): pi = i
		var mi: MeshInstance3D = tr.find_child("prop_%d" % pi, true, false) if pi >= 0 else null
		if mi == null:
			_expect(false, "%s %s node %d: no truss sprite (100 x 10 m) in the model at this node" % [road.track_name, g.label, n]); continue
		# the drawn lamp: the quad's corners by their uv, bilinear at (u, v); the nearer of the two lamps
		var arr := mi.mesh.surface_get_arrays(0)
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var c := {}
		for k in vs.size(): c[Vector2i(roundi(uv[k].x), roundi(uv[k].y))] = mi.global_transform * vs[k]
		var drawn := Vector3.INF
		for u: float in TRUSS_U:
			var top: Vector3 = (c[Vector2i(0, 0)] as Vector3).lerp(c[Vector2i(1, 0)], u)
			var bot: Vector3 = (c[Vector2i(0, 1)] as Vector3).lerp(c[Vector2i(1, 1)], u)
			var q := top.lerp(bot, TRUSS_V)
			if q.distance_to(p) < drawn.distance_to(p): drawn = q
		var foot := road.prop_pos[pi]
		var lat := (p - road.pos[n]).dot(road.right[n])
		var light := Vector3.INF
		for li in range(tl.node_first[n], tl.node_first[n + 1]):
			if tl.lamp_pos[li].distance_to(p) < 1.0: light = tl.lamp_pos[li]
		var under_girder := foot.y + GIRDER_LOW - light.y
		var near := _probe(p, p, true).x
		var roof := _probe(p, p, true).y
		var floor_d := _probe(p, p, true, Vector3.DOWN).y
		var h := light.y - road.pos[n].y
		if lat >= -road.verge_l[n] and lat <= road.verge_r[n]: over_road[n] = int(over_road.get(n, 0)) + 1
		print("%s %s node %d: %.3f m from the drawn lamp, lateral %.2f (verges %.2f / %.2f), light %.2f m above the node, %.2f m under the girder; nearest surface %.2f m, roof %.2f m above, floor %.2f m below" % [
			road.track_name, g.label, n, p.distance_to(drawn), lat, -road.verge_l[n], road.verge_r[n], h, under_girder, near, roof, floor_d])
		_expect(p.distance_to(drawn) < 0.05 and under_girder >= 2.5 and near >= 1.0 and roof >= 10.0 - GIRDER_LOW
				and floor_d >= 20.0 and h >= 20.0,
				"%s %s node %d: lamp in its truss sprite, light under the girder, free in the hall" % [road.track_name, g.label, n])
	for e: Array in g.lamps:
		var n := int(e[0])
		if over_road.has(n): continue
		over_road[n] = 0
		_expect(false, "%s %s node %d: no lamp of this truss over the road" % [road.track_name, g.label, n])
	_expect(not over_road.values().has(0) and not over_road.values().has(2), "%s %s: one lamp of each truss over the road (%s)" % [road.track_name, g.label, over_road])

func _process(_d: float) -> bool:
	f += 1
	if f < 5: return false
	var road: TrackRoad = main.get("road")
	var tl: TrackLights = main.get("track_lights")
	if road == null:
		print("no track loaded: run with -- --track=<T>"); print("track_lights: FAIL"); return true
	if f == 5:
		_expect(tl.lamp_count() > 0, "%s: %d lamps loaded" % [road.track_name, tl.lamp_count()])
		if tl.lamp_count() == 0: print("track_lights: FAIL"); return true
		_placement(road)
		seg = maxi(tl.lamp_node[0] - 12, 0) if not road.closed else tl.lamp_node[0] - 12
		seg_end = tl.lamp_node[tl.lamp_node.size() - 1] + 30
		if road.track_name == "TR4": seg = 1000; seg_end = 1023 + 30     # the tunnel over the wrap (1016 ... 15)
		if road.track_name == "TR6": dark_from = 345; seg_end = 420     # the mine without lamps from 325
		if road.track_name == "TR7": seg = 1010; seg_end = 1024 + 47 + 30   # the hall over the wrap (1022 ... 47)
		print("drive %d ... %d" % [seg, seg_end])
		return false
	# check the lights of the previous step, then put the car one node further
	var car: CarModel = main.get("car")
	if tl.active > TrackLights.POOL_SIZE: _expect(false, "segment %d: %d lights with energy" % [seg, tl.active])
	for l: OmniLight3D in tl.pool:
		if not is_finite(l.light_energy) or not l.global_position.is_finite():
			_expect(false, "segment %d: light %s NaN" % [seg, l.name])
	if not is_finite(car.pos.x) or not is_finite(car.pos.y) or not is_finite(car.height):
		_expect(false, "segment %d: car NaN" % seg)
	if tl.active > 0: lit_frames += 1
	if tl.refl_n > 0: refl_frames += 1
	_check_refl(tl, seg)
	if road.track_name == "TR3" and seg >= 494 and seg <= 516:
		barn_n += 1
		for p in TrackLights.POOL_SIZE:
			var li := tl.pool_lamp[p]
			if li >= 0 and tl.pool[p].visible and tl.lamp_class[li] == TrackLights.CLASSES.tunnel_bulb:
				barn_lit += 1; break
		if _reflects(tl, TrackLights.CLASSES.tunnel_bulb): barn_refl += 1
	if road.track_name == "TR7" and seg >= 1022 and seg <= 1024 + 47:
		hall_n += 1
		for p in TrackLights.POOL_SIZE:
			var li := tl.pool_lamp[p]
			if li >= 0 and tl.pool[p].visible and tl.lamp_class[li] == TrackLights.CLASSES.tunnel_truss:
				hall_lit += 1; break
		if _reflects(tl, TrackLights.CLASSES.tunnel_truss): hall_refl += 1
		for p in TrackLights.POOL_SIZE:      # energy without the fade-in weight (the distance fade is 1 up to 60 m)
			var li := tl.pool_lamp[p]
			if li >= 0 and tl.pool[p].visible and tl.pool_w[p] > 0.0 and tl.lamp_class[li] == TrackLights.CLASSES.tunnel_truss:
				hall_max = maxf(hall_max, tl.pool[p].light_energy / tl.pool_w[p])
	if dark_from >= 0 and seg >= dark_from + 10:
		dark_n += 1
		if tl.active > 0 or tl.refl_n > 0: dark_bad += 1
	if f % 2 == 0:
		seg += 1
		main.call("_start_at", seg)
	if seg <= seg_end: return false
	_expect(tl.max_active <= TrackLights.POOL_SIZE, "at most %d lights with energy (max seen %d)" % [TrackLights.POOL_SIZE, tl.max_active])
	if nolights:
		_expect(lit_frames == 0, "--nolights: no light shone (%d frames lit)" % lit_frames)
		_expect(refl_frames == 0, "--nolights: the car reflected no light (%d frames)" % refl_frames)
	else:
		_expect(lit_frames > 20, "lights shone in the lamp stretch (%d frames lit)" % lit_frames)
		_expect(refl_frames > 20, "the car reflected lights in the lamp stretch (%d frames)" % refl_frames)
	if dark_from >= 0 and not nolights:
		_expect(dark_bad == 0, "no light and no car reflection from node %d on (mine without lamps; %d of %d frames lit)" % [dark_from + 10, dark_bad, dark_n])
	if road.track_name == "TR3":
		if nolights: _expect(barn_lit == 0 and barn_refl == 0, "--nolights: no bulb in the barn, none reflected")
		else:
			_expect(barn_lit == barn_n, "barn: a bulb light on in every frame (%d of %d)" % [barn_lit, barn_n])
			_expect(barn_refl == barn_n, "barn: the car reflects a bulb in every frame (%d of %d)" % [barn_refl, barn_n])
	if road.track_name == "TR7":
		if nolights: _expect(hall_lit == 0 and hall_refl == 0, "--nolights: no truss lamp in the hall, none reflected")
		else:
			_expect(hall_lit == hall_n, "hall: a truss light on in every frame (%d of %d)" % [hall_lit, hall_n])
			_expect(hall_refl == hall_n, "hall: the car reflects a truss lamp in every frame (%d of %d)" % [hall_refl, hall_n])
			var full := float(TrackLights.CLASSES.tunnel_truss.energy) * TrackLights.strength
			_expect(hall_max > 0.9 * full, "hall: truss lights at full class energy outside a tunnel (max %.2f of %.2f)" % [hall_max, full])
	print("track_lights: " + ("PASS" if fails == 0 else "FAIL"))
	return true
