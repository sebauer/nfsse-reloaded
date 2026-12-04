extends SceneTree
# Tunnel lights (track_lights.gd, lights/tunnels_<T>.json). Needs the track:
#   Godot --headless --path . -s res://verify/track_lights.gd -- --track=CY1 [--nolights]
#     1. Placement: the painted lamp of the first entry of every group lies on the track model's surface (distance
#        to the nearest triangle of the glb, raw position before the inset) and, straight above the road, below the
#        roof (ray up from the road: the first roof hit is at the lamp's height for ceiling lamps). Groups of hanging
#        prop bulbs ("prop": TR3's barn, slot 34), every lamp: it is the bulb drawn in its truss sprite (foot + 0.30 m
#        up, 0.04 m across), above the road centre, well below the roof, and its light hangs at least 1 m under the
#        truss crossbeam (sprite foot + 1.22 m) and at least 6 m above the road.
#     2. Drive: the car put on every node from 12 before the first lamp to 30 past the last (one node per 2 frames):
#        never more than POOL_SIZE lights with energy, no NaN in lights or car; lights on in the lamp stretch (off with
#        --nolights); after the lamps (TR6 mine from node 340) all lights fade out. TR3: a bulb lights the barn and
#        the car's lamp row there has the bulbs' spacing (4 nodes).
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

func _initialize() -> void:
	nolights = "--nolights" in OS.get_cmdline_user_args()
	var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
	main = sc.instantiate()
	root.add_child(main)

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

## Distance from `p` to the track model and the first hit of a ray straight up from `from`.
func _probe(p: Vector3, from: Vector3) -> Vector2:
	var tr: Node3D = main.get("track_root")
	var dmin := INF; var up := INF
	for mi: MeshInstance3D in tr.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null: continue
		var xf := mi.global_transform
		var box := xf * mi.mesh.get_aabb()
		if not box.grow(2.0).has_point(p) and not (from.x >= box.position.x - 1 and from.x <= box.end.x + 1 and from.z >= box.position.z - 1 and from.z <= box.end.z + 1): continue
		var fc := mi.mesh.get_faces()
		for i in range(0, fc.size(), 3):
			var a := xf * fc[i]; var b := xf * fc[i + 1]; var c := xf * fc[i + 2]
			dmin = minf(dmin, _closest_on_tri(p, a, b, c).distance_to(p))
			var hit: Variant = Geometry3D.ray_intersects_triangle(from, Vector3.UP, a, b, c)
			if hit != null: up = minf(up, (hit as Vector3).y - from.y)
	return Vector2(dmin, up)

func _placement(road: TrackRoad) -> void:
	var path := "res://lights/tunnels_%s.json" % road.track_name
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	for g: Dictionary in d.groups:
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
	if road.track_name == "TR3" and seg >= 494 and seg <= 516:
		barn_n += 1
		for p in TrackLights.POOL_SIZE:
			var li := tl.pool_lamp[p]
			if li >= 0 and tl.pool[p].visible and tl.lamp_class[li] == TrackLights.CLASSES.tunnel_bulb:
				barn_lit += 1; break
	if dark_from >= 0 and seg >= dark_from + 10:
		dark_n += 1
		if tl.active > 0: dark_bad += 1
	if f % 2 == 0:
		seg += 1
		main.call("_start_at", seg)
	if seg <= seg_end: return false
	_expect(tl.max_active <= TrackLights.POOL_SIZE, "at most %d lights with energy (max seen %d)" % [TrackLights.POOL_SIZE, tl.max_active])
	if nolights: _expect(lit_frames == 0, "--nolights: no light shone (%d frames lit)" % lit_frames)
	else: _expect(lit_frames > 20, "lights shone in the lamp stretch (%d frames lit)" % lit_frames)
	if dark_from >= 0 and not nolights:
		_expect(dark_bad == 0, "no light from node %d on (mine without lamps; %d of %d frames lit)" % [dark_from + 10, dark_bad, dark_n])
		_expect(tl.car_lamp(400).a == 0.0 and tl.car_lamp(260).a == 1.0, "car lamp row: on at 260, none at 400")
	if road.track_name == "TR3":
		if nolights: _expect(barn_lit == 0, "--nolights: no bulb in the barn")
		else: _expect(barn_lit == barn_n, "barn: a bulb light on in every frame (%d of %d)" % [barn_lit, barn_n])
		var sp := tl.car_spacing_at(505); var sg := tl.car_spacing_at(90)
		_expect(tl.car_lamp(505).a == 1.0 and sp > 20.0 and sp < 30.0 and sg > 10.0 and sg < 15.0 and tl.car_lamp(470).a == 0.0,
				"car lamp row: barn %.1f m, galleries %.1f m, none at 470" % [sp, sg])
	print("track_lights: " + ("PASS" if fails == 0 else "FAIL"))
	return true
