extends SceneTree
# Tunnel lights (track_lights.gd, data/lights/tunnels_<T>.json). Needs the track:
#   Godot --headless --path . -s res://verify/track_lights.gd -- --track=CY1 [--nolights]
#     0. Street lamps only in a dark scene (TrackLights.street_on, _street_check): off on CL1 / CL1 R, on on CL1 T and
#        TR3; the loaded track and variant has all street lamps of street_<T>.json or none (day: placement and drive
#        leave them out; a day scene with street lamps only ends here).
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
#     2. Drive: the car put on every node from 12 before the first lamp to 30 past the last (one node per NODE_TIME of
#        game time, at least 2 frames, Engine.time_scale TIME_SCALE: the pace of a car at about 250 km/h):
#        never more than POOL_SIZE lights with energy, no NaN in lights or car; lights on in the lamp stretch (off with
#        --nolights); after the lamps (TR6 mine from node 340) all lights fade out. Car reflections (car_lights, fed by
#        main.gd every frame): at most CarMesh.LIGHT_MAX, finite, a size > 0, radiance within the class's radiance × file gain × "Light
#        strength"; reflected lights in the lamp stretch, none with --nolights or in TR6's dark mine. TR3: a bulb
#        lights the barn and the car reflects a bulb there. TR7: driven over the wrap (1010 ... 47 + 30); a truss light
#        shines in every frame in the hall (nodes 1022 ... 47) at full class energy (no OUTSIDE_GAIN), and the car
#        reflects a truss lamp.
#     3. Lamps of roadside sprites (data/lights/street_<T>.json, fire_<T>.json, signs_<T>.json, foundry_<T>.json: groups with "prop" and
#        "uv"), every lamp: its prop index belongs to its node and to the group's sprite slot size, the lamp is the lens
#        drawn on the glb quad prop_<i> read at the group's uv (< 0.05 m), the light (after the inset) is above the node
#        (street lamps at least 4 m, fire 1 m, signs 0.5 m above the quad's foot) and at least MIN_CLEAR m from any track
#        surface (props left out); for the curved lamps with rotation 0 left / 128 right of the road (as the game places them for this road) the
#        lens is nearer the road centre than the pole.
#        While driving, at every lamp's node a light of its class shines (not with --nolights). Pool: max lamps in
#        reach (`max_wanted`), the peak of lamps ranked within fade_near() (`max_near`) and the longest search window
#        (`max_window`, nodes) are printed; `max_near` <= POOL_SIZE, the window ahead covers fade_far() along the
#        road, and whenever more lamps are in reach than POOL_SIZE, the first one left without a light ranks at least
#        fade_near() away (no lamp within the full-energy distance goes dark). A lamp of a frame table whose current
#        frame is off (gain 0) counts when a pool light is assigned to it.
#     4. Knocked over (TrackRoad.knocked): the car parked at a sprite lamp (the first sprite group's first lamp and the
#        first lamp of the first group of each KNOCK_CLASSES class: TR4's barrier flasher, TR7's chevron sign (both
#        lamps of a sprite), CY1's LED sign), its light assigned; the prop knocked over: the light fades out and the car
#        stops reflecting it; stood up again: it comes back.
#     5. Animated ("anim" of fire_<T>.json, signs_<T>.json): the group's delay and frame count equal the description's
#        in <T>_anim.json (and frame_rgb has one colour per frame), anim_gain and anim_color follow main.gd
#        prop_anim_frame's frame for clocks 0 ... 400 (and frame 0 with "Animated props" off), the energy of every
#        shining animated light equals class energy × strength × gain × fade weight × distance fade × frame gain × a
#        flicker factor within [1 - flicker, 1] (1 for steady classes), its colour the frame's. Alternating groups (several
#        flasher / chevron groups of one prop): per frame exactly one on (gains 0 / 1), every sprite in each group.
#     6. Barrier tubes (data/lights/edge_<T>.json), every lamp: it lies on a triangle of a tube material (the file's "tube"
#        textures) at the tube's centre row (|v - row| < 0.02 of the texture, < 0.03 m from the triangle), 0.2 ... 1.5 m
#        above the banked road plane, 0.5 ... 3.5 m outside the invisible wall, the light at least MIN_CLEAR m from
#        any track surface; per side one lamp every 4 nodes through the file's node runs (no gap); while driving a
#        light of the class shines at every lamp's node.
#     7. Obelisks (data/lights/towers_<T>.json), every lamp: it lies on a triangle of the file's texture at its uv (u tiled,
#        < 0.03 m, uv within 0.01), 10 ... 18 m outside the road edge, the line from it to 2.5 m above the nearest road
#        point crosses no track surface (props left out), the light at least MIN_CLEAR m from any track surface; per
#        side one lamp every 4 nodes through the file's runs; while driving a light of the class shines at every
#        lamp's node.
#     8. Lamps above a glowing floor texture (a group with "surface": TR7's molten channel, foundry_TR7.json), every lamp:
#        straight below it the first track surface is the texture, "above" m down (± 0.2), at its row v (± 0.035); the
#        light clear of the model; one lamp every "step" nodes (default 4; TR7's channel 8) through the runs; a light of
#        the class at every lamp's node.
#     9. Car shadows (TrackLights.car_shadows, every frame of the drive and the knocked test): at most shadow_count
#        lights with shadow_enabled, each with shadow_caster_mask = CarMesh.CAR_LAYER (only the car casts) and shining;
#        every light holding a shadow contributes at least shadow_min ("Light shadow threshold") at the car and is
#        among the shadow_count lights contributing most there (its score × SHADOW_HYST at least the n-th best score);
#        shadow_opacity never jumps (per frame at most dt / SHADOW_FADE_TIME × shadow_opacity, except when the light
#        itself is dark); shadows were cast in the lamp stretch wherever a lit light reached the threshold at the car
#        (in at least SHADOW_EL_SHARE of the frames where some light's contribution at the car is at least shadow_min;
#        when no light reaches it anywhere, e.g. CY2 by day with its street lamps off, the reason is printed and no
#        shadow is expected; none with --nolights, none in TR6's dark mine). TR4:
#        in the barrier tube stretch (nodes TUBE_FROM ... TUBE_TO), in the frames where a tube light (edge_tube)
#        contributes at least shadow_min at the car, a tube light holds a car shadow (at least TUBE_SHADOW_SHARE of
#        them: a newcomer may wait for a fading slot); the holders per frame there are printed (mean, max). The car
#        drives in the right lane: the right tubes are 7 ... 9 m away, the left ones 14 ... 15 m (score about 0.05).
#     Prints PASS / FAIL.
var main: Node
var f := 0
var fails := 0
var street_lit := true       # section 0: street lamps on for this track and variant (TrackLights.street_on)
var street_file := 0         # ... lamps in street_<T>.json on the road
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
const KNOCK_CLASSES := ["flasher", "chevron", "led_sign"]   # knocked test: these sign classes too
const MIN_CLEAR := 0.3       # m: a sprite lamp's light at least this far from any track surface (props left out)
var prop_groups: Array = []  # [kind, group] of the sprite lamp files (street / fire)
var lamp_nodes := {}         # node -> [classes of its sprite lamps] (drive: a light of each must shine there)
var at_lamp_n := 0           # drive: lamp nodes visited
var at_lamp_lit := 0         # ... with a light of the lamp's class shining
var at_lamp_miss: Array = [] # the first few nodes without
var min_cut := INF           # smallest rank distance of a lamp left without a light (pool full)
var fire_bad := 0            # fire lights whose energy does not follow the frame table
var fire_n := 0
var phase := 0               # 0 drive, 1.. knocked test
var kn_li := -1              # knocked test: lamp index (the first lamp of the prop under test)
var kn_f := 0
var kn_tests: Array = []     # knocked test: lamp entries still to test
var kn_lis: Array = []       # lamp indices of the prop under test (a flasher has two)
const NODE_TIME := 0.085    # s of game time per node in the drive: about 70 m/s (250 km/h), a fast car's pace
const TIME_SCALE := 4.0     # Engine.time_scale of the drive: fewer frames per node, game time unchanged
var node_t := 0.0           # game time at the current node
var node_f := 0             # frames at the current node
var barn_refl := 0           # TR3: barn frames with a reflected bulb
var hall_refl := 0           # TR7: hall frames with a reflected truss lamp
var sh_prev := PackedFloat32Array()   # car shadows: shadow_opacity of each pool light in the previous frame
var sh_frames := 0           # frames with a car shadow
var sh_bad := 0              # frames breaking a car shadow rule
var sh_jump := 0.0           # largest opacity step seen, in units of the allowed step
var sh_msgs: Array = []
var sh_max := 0
var sh_dt := 0.0
var sh_el := 0               # frames where some lit light contributes at least shadow_min at the car
var sh_el_on := 0            # ... of them with a car shadow
var sh_best := 0.0           # largest contribution of a light at the car seen (the reason when sh_el is 0)
const SHADOW_EL_SHARE := 0.95
const TUBE_FROM := 30        # TR4: barrier tube stretch checked in section 9 (tubes 16 ... 1012, the start left out)
const TUBE_TO := 1000
const TUBE_SHADOW_SHARE := 0.95
var tube_n := 0              # TR4: frames in the tube stretch
var tube_el := 0             # ... with a tube light at or above the threshold at the car
var tube_sh := 0             # ... of them with a tube light holding a car shadow
var tube_hold := 0           # ... sum of the holders (mean = tube_hold / tube_n)
var tube_hold_max := 0
var tube_tubes := 0          # ... sum of the tube lights among the holders

func _initialize() -> void:
	Engine.time_scale = TIME_SCALE
	nolights = "--nolights" in OS.get_cmdline_user_args()
	var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
	main = sc.instantiate()
	root.add_child(main)

## The car's reflected lights of this frame (TrackLights.car_lights): count, finite, size, radiance bound.
func _check_refl(tl: TrackLights, s: int) -> void:
	if tl.refl_n > CarMesh.LIGHT_MAX:
		_expect(false, "segment %d: %d reflected lights" % [s, tl.refl_n])
	var rmax := 0.0
	for c: Dictionary in TrackLights.CLASSES.values(): rmax = maxf(rmax, float(c.radiance))
	var gmax := 1.0                     # the file gains (street lamps of the T variants up to 1.5)
	for g in tl.lamp_gain: gmax = maxf(gmax, float(g))
	rmax *= TrackLights.strength * gmax * 1.001
	for k in tl.refl_n:
		var ps := tl.refl_ps[k]; var cl := tl.refl_cl[k]
		if not (ps.is_finite() and cl.is_finite()) or ps.w <= 0.0 or cl.x < 0.0 or cl.y < 0.0 or cl.z < 0.0 or maxf(cl.x, maxf(cl.y, cl.z)) > rmax:
			_expect(false, "segment %d: reflected light %d bad: %s %s" % [s, k, ps, cl])

## Car shadows of this frame (section 9).
func _check_shadows(tl: TrackLights, s: int, dt: float) -> void:
	if sh_prev.is_empty(): sh_prev.resize(TrackLights.POOL_SIZE)
	var n := TrackLights.shadow_count
	var best: Array[float] = []
	for p in TrackLights.POOL_SIZE:
		if tl.shadow_score[p] >= TrackLights.shadow_min and tl.shadow_score[p] > 0.0: best.append(tl.shadow_score[p])
	best.sort(); best.reverse()
	var nth: float = best[n - 1] if n > 0 and best.size() >= n else 0.0
	var on := 0; var bad := ""
	# the state checked is the previous frame's (main.gd ran after this script then): its dt is not this one
	var allow := maxf(dt, sh_dt) / TrackLights.SHADOW_FADE_TIME * TrackLights.shadow_opacity + 1e-4
	sh_dt = dt
	for p in TrackLights.POOL_SIZE:
		var l := tl.pool[p]
		if l.shadow_enabled:
			on += 1
			if l.shadow_caster_mask != CarMesh.CAR_LAYER: bad += " light %d caster mask %x" % [p, l.shadow_caster_mask]
			if not l.visible: bad += " light %d dark with a shadow" % p
		if tl.shadow_on.has(p) and tl.shadow_score[p] < TrackLights.shadow_min:
			bad += " light %d holds a shadow with score %.3f below the threshold %.3f" % [p, tl.shadow_score[p], TrackLights.shadow_min]
		if tl.shadow_on.has(p) and tl.shadow_score[p] * TrackLights.SHADOW_HYST < nth * 0.999:
			bad += " light %d holds a shadow with score %.3f, n-th best %.3f" % [p, tl.shadow_score[p], nth]
		var o := l.shadow_opacity if l.shadow_enabled else 0.0
		if l.visible and absf(o - sh_prev[p]) > 0.0:
			sh_jump = maxf(sh_jump, absf(o - sh_prev[p]) / allow)
			if absf(o - sh_prev[p]) > allow * 1.05: bad += " light %d opacity %.3f -> %.3f" % [p, sh_prev[p], o]
		sh_prev[p] = o
	if on > n: bad += " %d shadows (max %d)" % [on, n]
	sh_max = maxi(sh_max, on)
	if on > 0: sh_frames += 1
	if not best.is_empty():
		sh_el += 1
		if on > 0: sh_el_on += 1
	for p in TrackLights.POOL_SIZE: sh_best = maxf(sh_best, tl.shadow_score[p])
	var road: TrackRoad = main.get("road")
	if road.track_name == "TR4" and phase == 0 and s >= TUBE_FROM and s <= TUBE_TO and not nolights:
		tube_n += 1; tube_hold += tl.shadow_on.size(); tube_hold_max = maxi(tube_hold_max, tl.shadow_on.size())
		var tubes := 0; var eligible := false
		for p in TrackLights.POOL_SIZE:
			if tl.pool_lamp[p] < 0 or tl.lamp_class[tl.pool_lamp[p]] != TrackLights.CLASSES.edge_tube: continue
			if tl.shadow_on.has(p): tubes += 1
			if tl.shadow_score[p] >= TrackLights.shadow_min and tl.shadow_score[p] > 0.0: eligible = true
		tube_tubes += tubes
		if eligible:
			tube_el += 1
			if tubes > 0: tube_sh += 1
	if bad != "":
		sh_bad += 1
		if sh_msgs.size() < 6: sh_msgs.append("segment %d:%s" % [s, bad])

## Whether the car reflects a lamp of class `cls` (told by its size) with radiance.
func _reflects(tl: TrackLights, cls: Dictionary) -> bool:
	for k in tl.refl_n:
		if is_equal_approx(tl.refl_ps[k].w, float(cls.size)) and tl.refl_cl[k].x + tl.refl_cl[k].y + tl.refl_cl[k].z > 0.0: return true
	return false

## Section 0, street lamps only in a dark scene (TrackLights.street_on): CL1 standard and CL1/R are day scenes without
## street lamps, CL1/T and TR3 dark scenes with them; the loaded track and variant has all lamps of street_<T>.json
## (on the road) when street_on, none otherwise.
func _street_check(road: TrackRoad, tl: TrackLights) -> void:
	_expect(not TrackLights.street_on("CL1") and not TrackLights.street_on("CL1", "R") and TrackLights.street_on("CL1", "T")
			and TrackLights.street_on("TR3"), "street lamps: off on CL1 and CL1/R (day), on on CL1/T and TR3 (dark)")
	var v: String = main.get("variant")
	street_lit = TrackLights.street_on(road.track_name, v)
	var sp := GamePaths.light_json(TrackLights.STREET_KIND, road.track_name)
	if not FileAccess.file_exists(sp): return
	var sd: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(sp))
	var classes := {}
	for g: Dictionary in sd.groups:
		classes[TrackLights.CLASSES[g["class"]]] = true
		for e: Array in g.lamps:
			if int(e[0]) >= 0 and int(e[0]) < road.count: street_file += 1
	var loaded := 0
	for i in tl.lamp_count():
		if classes.has(tl.lamp_class[i]): loaded += 1
	_expect(loaded == (street_file if street_lit else 0), "%s%s: %d of %d street lamps loaded (%s scene)" % [
		road.track_name, "/" + v if v != "" else "", loaded, street_file, "dark" if street_lit else "day"])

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
	for kind: String in ["street", "fire", "signs", "foundry"]:
		var sp := GamePaths.light_json(kind, road.track_name)
		if not FileAccess.file_exists(sp): continue
		if kind == TrackLights.STREET_KIND and not street_lit: continue   # day scene: not loaded (section 0)
		var sd: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(sp))
		for g: Dictionary in sd.groups:
			if g.has("surface"):
				_surface_lamps(road, g); continue
			prop_groups.append([kind, g])
			_sprite_lamps(road, kind, g)
			for e: Array in g.lamps:
				if not lamp_nodes.has(int(e[0])): lamp_nodes[int(e[0])] = []
				(lamp_nodes[int(e[0])] as Array).append(TrackLights.CLASSES[g["class"]])
	var ep := GamePaths.light_json("edge", road.track_name)
	if FileAccess.file_exists(ep):
		var ed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ep))
		_edge_lamps(road, ed)
		for g: Dictionary in ed.groups:
			for e: Array in g.lamps:
				if not lamp_nodes.has(int(e[0])): lamp_nodes[int(e[0])] = []
				(lamp_nodes[int(e[0])] as Array).append(TrackLights.CLASSES[g["class"]])
	var tp := GamePaths.light_json("towers", road.track_name)
	if FileAccess.file_exists(tp):
		var td: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(tp))
		_tower_lamps(road, td)
		for g: Dictionary in td.groups:
			for e: Array in g.lamps:
				if not lamp_nodes.has(int(e[0])): lamp_nodes[int(e[0])] = []
				(lamp_nodes[int(e[0])] as Array).append(TrackLights.CLASSES[g["class"]])
	var path := GamePaths.light_json("tunnels", road.track_name)
	if not FileAccess.file_exists(path): return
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

## The point of the glb quad of prop `pi` at texture (u, v) (corners by their uv, bilinear), INF without a quad.
func _quad_point(pi: int, u: float, v: float) -> Vector3:
	var tr: Node3D = main.get("track_root")
	var mi: MeshInstance3D = tr.find_child("prop_%d" % pi, true, false)
	if mi == null: return Vector3.INF
	var arr := mi.mesh.surface_get_arrays(0)
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var c := {}
	for k in vs.size(): c[Vector2i(roundi(uv[k].x), roundi(uv[k].y))] = mi.global_transform * vs[k]
	var top: Vector3 = (c[Vector2i(0, 0)] as Vector3).lerp(c[Vector2i(1, 0)], u)
	var bot: Vector3 = (c[Vector2i(0, 1)] as Vector3).lerp(c[Vector2i(1, 1)], u)
	return top.lerp(bot, v)

## Lamps of roadside sprites (street lamps, fire barrels): every lamp against the lens drawn on its glb quad.
func _sprite_lamps(road: TrackRoad, kind: String, g: Dictionary) -> void:
	var tl: TrackLights = main.get("track_lights")
	var uv: Array = g.uv
	var size := Vector2.ZERO
	var worst := 0.0; var low := INF; var clear := INF; var bad := 0; var inward := 0; var inward_n := 0; var far := 0
	var low_min := 4.0 if kind == "street" else (1.0 if kind == "fire" else 0.5)
	for e: Array in g.lamps:
		var n := int(e[0]); var pi := int(e[4])
		var p := Vector3(-float(e[1]), float(e[2]), float(e[3]))
		var ok := pi >= 0 and pi < road.prop_node.size() and road.prop_node[pi] == n
		if ok and size == Vector2.ZERO: size = road.prop_size[pi]
		ok = ok and road.prop_size[pi].is_equal_approx(size)
		var drawn := _quad_point(pi, float(uv[0]), float(uv[1])) if ok else Vector3.INF
		var foot := _quad_point(pi, float(uv[0]), 1.0) if ok else Vector3.INF
		var light := Vector3.INF
		for li in range(tl.node_first[n], tl.node_first[n + 1]):
			if tl.lamp_raw[li].distance_to(p) < 0.01 and tl.lamp_prop[li] == pi: light = tl.lamp_pos[li]
		var d := p.distance_to(drawn)
		# height of the light above the road below it (street) or above the sprite's foot (fire)
		var h := light.y - (road.pos[n].y if kind == "street" else foot.y)
		if kind == "street":   # the ground under a lamp beside a slope: the lower of node and sprite foot
			h = light.y - minf(road.pos[n].y, _quad_point(pi, 0.5, 1.0).y)
		var c := _probe(light, light, true).x if light.is_finite() else 0.0
		worst = maxf(worst, d); low = minf(low, h); clear = minf(clear, c)
		if c < 1.0: print("  near the model: node %d prop %d: light %.2f m from the nearest track surface, %.2f m up" % [n, pi, c, h])
		var rot := road.prop_rotation[pi] if ok else -1
		if kind == "street" and (rot == 0 or rot == 128) and absf(float(uv[0]) - 0.5) > 0.2:
			# rotation 0 is drawn for a lamp left of the road, 128 for one right of it (EXE.md): then the arm must point
			# to the road. A lamp standing on the other side for its rotation faces away from this road on purpose (CY:
			# lamps of the city's other streets, some on upper levels 20 ... 50 m to the side): counted, not checked.
			var centre := (road.verge_r[n] - road.verge_l[n]) * 0.5
			var pole := _quad_point(pi, 0.5 - (float(uv[0]) - 0.5), 1.0)   # the pole: the other side of the sprite
			var pl := (pole - road.pos[n]).dot(road.right[n]); var hl := (p - road.pos[n]).dot(road.right[n])
			if (rot == 0) == (pl < centre):
				inward_n += 1
				if absf(hl - centre) < absf(pl - centre): inward += 1
				else: print("  arm away from the road: node %d prop %d rot %d: lens lateral %.2f, pole %.2f, road centre %.2f" % [n, pi, rot, hl, pl, centre])
			else: far += 1
		if not (ok and d < 0.05 and h >= low_min and c >= MIN_CLEAR and light.is_finite()):
			bad += 1
			print("FAIL %s %s node %d prop %d: prop ok %s, %.3f m from the drawn lens, light %.2f m up, %.2f m from the model" % [
				road.track_name, g.label, n, pi, ok, d, h, c])
	print("%s %s (%s, slot %d, %s m): %d lamps; lens max %.3f m off the glb quad; light at least %.2f m up, at least %.2f m from the model; arm towards the road %d of %d (%d standing on the other side for their rotation: facing another street)" % [
		road.track_name, g.label, kind, int(g.prop), size, g.lamps.size(), worst, low, clear, inward, inward_n, far])
	_expect(bad == 0 and inward == inward_n, "%s %s: every lamp on its sprite's lens, above the road, clear of the model" % [road.track_name, g.label])

## Lamps above a glowing floor texture (TR7's molten channel, a group with "surface"): straight below every lamp the
## first track surface is a triangle of the texture, `above` m down (± 0.2: the strip's quads are not planar), at the texture row v (± 0.035, u tiled);
## the light clear of the model; one lamp every `step` nodes (default 4) through the surface's runs (no gap).
func _surface_lamps(road: TrackRoad, g: Dictionary) -> void:
	var tl: TrackLights = main.get("track_lights")
	var tr: Node3D = main.get("track_root")
	var sf: Dictionary = g.surface
	var tex := str(sf.texture); var row := float(sf.v); var above := float(sf.above); var every := int(sf.get("step", 4))
	var tris := []                     # [a, b, c, uv a, uv b, uv c, is the texture]
	for mi: MeshInstance3D in tr.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or str(mi.name).begins_with("prop_") or str(mi.get_parent().name).begins_with("prop_"): continue
		for s in mi.mesh.get_surface_count():
			if mi.mesh is ArrayMesh and (mi.mesh as ArrayMesh).surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES: continue   # debug lines
			var m := mi.mesh.surface_get_material(s)
			var is_tex := m != null and m.resource_name.ends_with(tex)
			var arr := mi.mesh.surface_get_arrays(s)
			var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var uv := PackedVector2Array()
			if arr[Mesh.ARRAY_TEX_UV] != null: uv = arr[Mesh.ARRAY_TEX_UV]
			if uv.size() != vs.size(): uv.resize(vs.size()); is_tex = false     # no uv (debug lines): never the texture
			var idx := PackedInt32Array()
			if arr[Mesh.ARRAY_INDEX] != null: idx = arr[Mesh.ARRAY_INDEX]
			else: idx = PackedInt32Array(range(vs.size()))                       # not indexed
			for k in range(0, idx.size(), 3):
				tris.append([mi.global_transform * vs[idx[k]], mi.global_transform * vs[idx[k + 1]], mi.global_transform * vs[idx[k + 2]],
						uv[idx[k]], uv[idx[k + 1]], uv[idx[k + 2]], is_tex])
	var bad := 0; var dmin := INF; var dmax := -INF; var vmax := 0.0; var clear := INF
	var nodes := {}
	for e: Array in g.lamps:
		var n := int(e[0]); nodes[n] = true
		var p := Vector3(-float(e[1]), float(e[2]), float(e[3]))
		var best := INF; var hit_tex := false; var hv := 1.0
		for t: Array in tris:
			var a: Vector3 = t[0]
			if absf(a.x - p.x) > 80.0 or absf(a.z - p.z) > 80.0: continue
			var h: Variant = Geometry3D.ray_intersects_triangle(p, Vector3.DOWN, a, t[1], t[2])
			if h == null: continue
			var d := p.y - (h as Vector3).y
			if d < best:
				best = d; hit_tex = t[6]
				var w := Geometry3D.get_triangle_barycentric_coords(h, a, t[1], t[2])
				var v: float = w.x * (t[3] as Vector2).y + w.y * (t[4] as Vector2).y + w.z * (t[5] as Vector2).y
				hv = absf(v - floorf(v) - row)
		var light := Vector3.INF
		for li in range(tl.node_first[n], tl.node_first[n + 1]):
			if tl.lamp_raw[li].distance_to(p) < 0.01: light = tl.lamp_pos[li]
		var c := _probe(light, light, true).x if light.is_finite() else 0.0
		dmin = minf(dmin, best); dmax = maxf(dmax, best); vmax = maxf(vmax, hv); clear = minf(clear, c)
		if not (hit_tex and absf(best - above) <= 0.2 and hv <= 0.035 and c >= MIN_CLEAR):
			bad += 1
			print("FAIL %s %s node %d: floor %.2f m below (%s), row off by %.3f, light %.2f m from the model" % [road.track_name, g.label, n, best, tex if hit_tex else "another texture", hv, c])
	var gaps := 0
	for r: String in str(sf.runs).split(","):
		var ab := r.strip_edges().split("-")
		for n in range(int(ab[0]), int(ab[1]) + 1):
			if n % every == 0 and not nodes.has(n): gaps += 1
	print("%s %s: %d lamps; %s %.2f ... %.2f m below, row max %.3f off; light at least %.2f m from the model; %d gaps in %s" % [
		road.track_name, g.label, g.lamps.size(), tex, dmin, dmax, vmax, clear, gaps, sf.runs])
	_expect(bad == 0 and gaps == 0 and nodes.size() == g.lamps.size(), "%s %s: every lamp %.1f m above the %s band, clear of the model, one every %d nodes" % [road.track_name, g.label, above, tex, every])
	for e: Array in g.lamps:
		if not lamp_nodes.has(int(e[0])): lamp_nodes[int(e[0])] = []
		(lamp_nodes[int(e[0])] as Array).append(TrackLights.CLASSES[g["class"]])

## Barrier tubes: every lamp on a tube triangle at the tube's row, beside the road, clear of the model; no gaps.
func _edge_lamps(road: TrackRoad, d: Dictionary) -> void:
	var tl: TrackLights = main.get("track_lights")
	var tr: Node3D = main.get("track_root")
	var rows: Dictionary = d.tube.textures
	var tris := []                     # [a, b, c, uv a, uv b, uv c, row]
	for mi: MeshInstance3D in tr.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null: continue
		for sf in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(sf)
			var row := -1.0
			for t: String in rows:
				if m and m.resource_name.ends_with(t): row = float(rows[t])
			if row < 0.0: continue
			var arr := mi.mesh.surface_get_arrays(sf)
			var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			for t in range(0, idx.size(), 3):
				tris.append([mi.global_transform * vs[idx[t]], mi.global_transform * vs[idx[t + 1]], mi.global_transform * vs[idx[t + 2]],
						uv[idx[t]], uv[idx[t + 1]], uv[idx[t + 2]], row])
	for g: Dictionary in d.groups:
		var bad := 0; var worst_d := 0.0; var worst_v := 0.0; var hmin := INF; var hmax := -INF; var omin := INF; var omax := -INF; var clear := INF
		var nodes := {}
		for e: Array in g.lamps:
			var n := int(e[0]); nodes[n] = true
			var p := Vector3(-float(e[1]), float(e[2]), float(e[3]))
			var best := INF; var bv := 1.0
			for t: Array in tris:
				var a: Vector3 = t[0]
				if a.distance_squared_to(p) > 400.0: continue
				var q := _closest_on_tri(p, a, t[1], t[2])
				var dq := q.distance_to(p)
				best = minf(best, dq)
				if dq < 0.03:      # a triangle through the lamp (the barrier strip and the fence can meet there): its row
					var w := Geometry3D.get_triangle_barycentric_coords(q, a, t[1], t[2])
					var v: float = w.x * (t[3] as Vector2).y + w.y * (t[4] as Vector2).y + w.z * (t[5] as Vector2).y
					bv = minf(bv, absf((v - floorf(v)) - float(t[6])))
			var fw := (road.pos[road.node(n + 1)] - road.pos[n]).normalized()
			var up := fw.cross(road.right[n]).normalized()
			if up.y < 0.0: up = -up
			var h := (p - road.pos[n]).dot(up)
			var lat := (p - road.pos[n]).dot(road.right[n])
			var right := lat > (road.verge_r[n] - road.verge_l[n]) * 0.5
			var out := (lat - road.barrier_r[n]) if right else (-road.barrier_l[n] - lat)
			var light := Vector3.INF
			for li in range(tl.node_first[n], tl.node_first[n + 1]):
				if tl.lamp_raw[li].distance_to(p) < 0.01: light = tl.lamp_pos[li]
			var c := _probe(light, light, true).x if light.is_finite() else 0.0
			worst_d = maxf(worst_d, best); worst_v = maxf(worst_v, bv); hmin = minf(hmin, h); hmax = maxf(hmax, h)
			omin = minf(omin, out); omax = maxf(omax, out); clear = minf(clear, c)
			if not (best < 0.03 and bv < 0.02 and h >= 0.2 and h <= 1.5 and out >= 0.5 and out <= 3.5 and c >= MIN_CLEAR):
				bad += 1
				print("FAIL %s %s node %d: %.3f m from a tube triangle, row off by %.3f, %.2f m above the road, %.2f m outside the wall, light %.2f m from the model" % [
					road.track_name, g.label, n, best, bv, h, out, c])
		# one lamp every 4 nodes through the runs of its side
		var runs: String = d.tube.runs_left if str(g.label).ends_with("left") else d.tube.runs_right
		var gaps := 0
		for r: String in runs.split(","):
			var ab := r.strip_edges().split("-")
			for n in range(int(ab[0]), int(ab[1]) + 1):
				if posmod(n - (0 if str(g.label).ends_with("left") else 2), 4) == 0 and not nodes.has(n): gaps += 1
		print("%s %s: %d lamps; tube triangle max %.3f m, row max %.3f off; %.2f ... %.2f m above the road, %.2f ... %.2f m outside the wall; light at least %.2f m from the model; %d gaps in %s" % [
			road.track_name, g.label, g.lamps.size(), worst_d, worst_v, hmin, hmax, omin, omax, clear, gaps, runs])
		_expect(bad == 0 and gaps == 0, "%s %s: every lamp on the tube, beside the road, clear of the model, one every 4 nodes" % [road.track_name, g.label])

## Obelisk lamps: every lamp on a triangle of the texture at its uv, beside the road, a free line to the road, no gaps.
func _tower_lamps(road: TrackRoad, d: Dictionary) -> void:
	var tl: TrackLights = main.get("track_lights")
	var tr: Node3D = main.get("track_root")
	var tex: String = d.tower.texture
	var tuv := Vector2(float(d.tower.uv[0]), float(d.tower.uv[1]))
	var tris := []                     # [a, b, c, uv a, uv b, uv c] of the texture
	var all := []                      # [a, b, c, aabb] of every track surface (props left out)
	for mi: MeshInstance3D in tr.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or str(mi.name).begins_with("prop_") or str(mi.get_parent().name).begins_with("prop_"): continue
		var xf := mi.global_transform
		var fc := mi.mesh.get_faces()
		for i in range(0, fc.size(), 3):
			var a := xf * fc[i]; var b := xf * fc[i + 1]; var c := xf * fc[i + 2]
			all.append([a, b, c, AABB(a, Vector3.ZERO).expand(b).expand(c)])
		for sf in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(sf)
			if m == null or not m.resource_name.ends_with(tex): continue
			var arr := mi.mesh.surface_get_arrays(sf)
			var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			for t in range(0, idx.size(), 3):
				tris.append([xf * vs[idx[t]], xf * vs[idx[t + 1]], xf * vs[idx[t + 2]], uv[idx[t]], uv[idx[t + 1]], uv[idx[t + 2]]])
	for g: Dictionary in d.groups:
		var bad := 0; var worst_d := 0.0; var worst_uv := 0.0; var omin := INF; var omax := -INF; var clear := INF
		var nodes := {}
		for e: Array in g.lamps:
			var n := int(e[0]); nodes[n] = true
			var p := Vector3(-float(e[1]), float(e[2]), float(e[3]))
			var best := INF; var buv := 1.0
			for t: Array in tris:
				var a: Vector3 = t[0]
				if a.distance_squared_to(p) > 400.0: continue
				var q := _closest_on_tri(p, a, t[1], t[2])
				var dq := q.distance_to(p)
				if dq < best:
					best = dq
					var w := Geometry3D.get_triangle_barycentric_coords(q, a, t[1], t[2])
					var u: Vector2 = (t[3] as Vector2) * w.x + (t[4] as Vector2) * w.y + (t[5] as Vector2) * w.z
					buv = Vector2(absf(u.x - floorf(u.x) - tuv.x), absf(u.y - tuv.y)).length()
			# outside the road edge: distance to the road surface (between the verges) of the nearest nodes
			var od := INF; var rq := Vector3.ZERO
			for k in range(n - 30, n + 31):
				var m := road.node(k)
				var lat := (p - road.pos[m]).dot(road.right[m])
				var q := road.pos[m] + road.right[m] * clampf(lat, -road.verge_l[m], road.verge_r[m])
				if q.distance_to(p) < od: od = q.distance_to(p); rq = q
			var target := rq + Vector3.UP * TrackLights.TARGET_HEIGHT
			var from := p + (target - p).normalized() * 0.3
			var hits := 0
			var box := AABB(from, Vector3.ZERO).expand(target).grow(0.5)
			for t: Array in all:
				if box.intersects(t[3]) and Geometry3D.segment_intersects_triangle(from, target, t[0], t[1], t[2]) != null: hits += 1
			var light := Vector3.INF
			for li in range(tl.node_first[n], tl.node_first[n + 1]):
				if tl.lamp_raw[li].distance_to(p) < 0.01: light = tl.lamp_pos[li]
			var c := _probe(light, light, true).x if light.is_finite() else 0.0
			worst_d = maxf(worst_d, best); worst_uv = maxf(worst_uv, buv); omin = minf(omin, od); omax = maxf(omax, od); clear = minf(clear, c)
			if not (best < 0.03 and buv < 0.01 and od >= 10.0 and od <= 18.0 and hits == 0 and c >= MIN_CLEAR):
				bad += 1
				print("FAIL %s %s node %d: %.3f m from a %s triangle, uv off by %.3f, %.1f m from the road, %d surfaces to the road, light %.2f m from the model" % [
					road.track_name, g.label, n, best, tex, buv, od, hits, c])
		var runs: String = d.tower.runs_left if str(g.label).ends_with("left") else d.tower.runs_right
		var gaps := 0
		for r: String in runs.split(","):
			var ab := r.strip_edges().split("-")
			for n in range(int(ab[0]), int(ab[1]) + 1):
				if posmod(n - (0 if str(g.label).ends_with("left") else 2), 4) == 0 and not nodes.has(n): gaps += 1
		print("%s %s: %d lamps; %s triangle max %.3f m, uv max %.4f off; %.1f ... %.1f m outside the road edge; free line to the road; light at least %.2f m from the model; %d gaps in %s" % [
			road.track_name, g.label, g.lamps.size(), tex, worst_d, worst_uv, omin, omax, clear, gaps, runs])
		_expect(bad == 0 and gaps == 0, "%s %s: every lamp on its obelisk, beside the road, a free line to it, one every 4 nodes" % [road.track_name, g.label])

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

## Whether a pool light of class `cls` shines (a lamp of a frame table in an off frame: assigned to a pool light).
func _shines(tl: TrackLights, cls: Dictionary) -> bool:
	for p in TrackLights.POOL_SIZE:
		var li := tl.pool_lamp[p]
		if li >= 0 and tl.lamp_class[li] == cls and (tl.pool[p].visible or (tl.pool_w[p] > 0.0 and tl.anim_gain(li) == 0.0)): return true
	return false

func _has_anim() -> bool:
	for pg: Array in prop_groups:
		if (pg[1] as Dictionary).has("anim"): return true
	return false

## Every shining light of an animated group: energy = class energy × strength × scene gain × gain × weight × distance fade ×
## frame gain × flicker, the flicker factor within [1 - flicker, 1]; its colour the frame's (anim_color).
func _check_fire(tl: TrackLights) -> void:
	var cam: Camera3D = main.get("cam")
	for p in TrackLights.POOL_SIZE:
		var li := tl.pool_lamp[p]
		if li < 0 or tl.lamp_anim[li] < 0 or not tl.pool[p].visible: continue
		var cls: Dictionary = tl.lamp_class[li]
		var fade := 1.0 - smoothstep(TrackLights.fade_near(), TrackLights.fade_far(), cam.global_position.distance_to(tl.lamp_pos[li]))
		var base := float(cls.energy) * TrackLights.strength * float(cls.get("outside", TrackLights.OUTSIDE_GAIN)) * tl.lamp_gain[li] * tl.pool_w[p] * fade * tl.anim_gain(li) \
				* (TrackLights.scene_gain if cls.has("outside") else 1.0)
		if base <= 1e-4: continue
		fire_n += 1
		var k := tl.pool[p].light_energy / base
		if k > 1.0001 or k < 1.0 - float(cls.flicker) - 1e-4: fire_bad += 1
		elif not tl.pool[p].light_color.is_equal_approx(tl.anim_color(li)): fire_bad += 1

## The frame tables against <T>_anim.json and main.gd prop_anim_frame.
func _anim_table(road: TrackRoad, tl: TrackLights) -> void:
	var aj: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(GamePaths.track_file(road.track_name, "_anim.json")))
	for pg: Array in prop_groups:
		var g: Dictionary = pg[1]
		if not g.has("anim"): continue
		var a: Dictionary = {}
		for x: Dictionary in aj.anim:
			if int(x.descr) == int(g.prop): a = x
		var fg: Array = g.anim.frame_gain
		var rgb: Array = g.anim.get("frame_rgb", [])
		_expect(not a.is_empty() and int(a.delay) == int(g.anim.delay) and int(a.frames) == fg.size() and (rgb.is_empty() or rgb.size() == fg.size()),
				"%s %s: frame table %d × %d = the description's animation (%s × %s)%s" % [road.track_name, g.label, fg.size(), g.anim.delay, a.get("frames"), a.get("delay"),
				", a colour per frame" if not rgb.is_empty() else ""])
		var li := -1                       # the group's first lamp (a prop can carry lamps of several groups)
		var e0: Array = g.lamps[0]
		var p0 := Vector3(-float(e0[1]), float(e0[2]), float(e0[3]))
		for i in tl.lamp_count():
			if tl.lamp_prop[i] == int(e0[4]) and tl.lamp_raw[i].distance_to(p0) < 0.01: li = i
		var bad := 0
		var keep_c := tl.race_clock; var keep_on := tl.anim_on
		var gc: Array = g.rgb
		for c in range(0, 401, 2):
			tl.race_clock = c; tl.anim_on = true
			var fr: int = main.prop_anim_frame(c, int(g.anim.delay), fg.size())
			var w: Array = rgb[fr] if not rgb.is_empty() else gc
			if not is_equal_approx(tl.anim_gain(li), float(fg[fr])) or not tl.anim_color(li).is_equal_approx(Color8(int(w[0]), int(w[1]), int(w[2]))): bad += 1
		tl.anim_on = false
		var w0: Array = rgb[0] if not rgb.is_empty() else gc
		if not is_equal_approx(tl.anim_gain(li), float(fg[0])) or not tl.anim_color(li).is_equal_approx(Color8(int(w0[0]), int(w0[1]), int(w0[2]))): bad += 1
		tl.race_clock = keep_c; tl.anim_on = keep_on
		_expect(li >= 0 and bad == 0, "%s %s: the light's frame gain and colour follow prop_anim_frame for clocks 0 ... 400 and are frame 0's with \"Animated props\" off (%d bad)" % [road.track_name, g.label, bad])

## Lamps of one prop in groups that alternate (TR7's chevrons, TR4's flashers: several groups of one class and prop,
## each with a frame table): per frame exactly one group is on (gains 0 / 1), and every sprite has a lamp in each group.
func _alternation(road: TrackRoad) -> void:
	var by := {}                       # "class/prop" -> [groups]
	for pg: Array in prop_groups:
		var g: Dictionary = pg[1]
		if not g.has("anim") or not str(g["class"]) in ["chevron", "flasher"]: continue
		var k := "%s/%d" % [g["class"], int(g.prop)]
		if not by.has(k): by[k] = []
		(by[k] as Array).append(g)
	for k: String in by:
		var gs: Array = by[k]
		var fc: int = (gs[0].anim.frame_gain as Array).size()
		var bad := 0
		for fr in fc:
			var on := 0
			for g: Dictionary in gs:
				var v := float(g.anim.frame_gain[fr])
				if v != 0.0 and v != 1.0: bad += 1
				if v == 1.0: on += 1
			if on != 1: bad += 1
		var props := {}
		for g: Dictionary in gs:
			for e: Array in g.lamps: props[int(e[4])] = int(props.get(int(e[4]), 0)) + 1
		for pi: int in props:
			if props[pi] != gs.size(): bad += 1
		_expect(gs.size() >= 2 and bad == 0, "%s %s: %d groups alternate, one on per frame (%d frames), every sprite has a lamp in each (%d sprites)" % [
				road.track_name, k, gs.size(), fc, props.size()])

## Knocked-over test: park at a sprite lamp, its light assigned; knock its prop over: off (every lamp of the prop),
## no reflection; stand it up: on. Tests the first sprite group's first lamp and the first barrier flasher (TR4).
func _knock_test(road: TrackRoad, tl: TrackLights) -> bool:
	kn_f += 1
	if phase == 1:
		if kn_tests.is_empty() and kn_li < 0:
			kn_tests.append(prop_groups[0][1].lamps[0])
			for kc: String in KNOCK_CLASSES:      # the first lamp of the first group of each class
				for pg: Array in prop_groups:
					if str((pg[1] as Dictionary)["class"]) == kc: kn_tests.append(pg[1].lamps[0]); break
		var e: Array = kn_tests.pop_front()
		kn_lis.clear()
		for i in tl.lamp_count():
			if tl.lamp_prop[i] == int(e[4]): kn_lis.append(i)
		kn_li = kn_lis[0]
		main.call("_start_at", int(e[0]) - 2)
		phase = 2; kn_f = 0
		return false
	var on := 0; var refl := false
	for p in TrackLights.POOL_SIZE:
		if tl.pool_lamp[p] in kn_lis and tl.pool_w[p] > 0.0: on += 1
	for k in tl.refl_n:
		var ps := tl.refl_ps[k]
		for li: int in kn_lis:
			if Vector3(ps.x, ps.y, ps.z).distance_to(tl.lamp_raw[li]) < 0.01: refl = true
	var pi := tl.lamp_prop[kn_li]
	if phase == 2 and kn_f > 60:       # parked: the lamps have faded in
		_expect(on == kn_lis.size(), "%s: the %d lamp(s) at node %d (prop %d) have a light with the prop standing" % [road.track_name, kn_lis.size(), tl.lamp_node[kn_li], pi])
		road.knocked[pi] = 1
		phase = 3; kn_f = 0
	elif phase == 3 and (on == 0 and not refl or kn_f > 3000):
		_expect(on == 0 and not refl, "%s: prop %d knocked over: its light(s) and reflection are off after %d frames" % [road.track_name, pi, kn_f])
		road.knocked[pi] = 0
		phase = 4; kn_f = 0
	elif phase == 4 and (on == kn_lis.size() or kn_f > 3000):
		_expect(on == kn_lis.size(), "%s: prop %d stood up again: its light(s) are back after %d frames" % [road.track_name, pi, kn_f])
		if not kn_tests.is_empty():
			phase = 1; return false
		_finish(road, tl)
		return true
	return false

func _process(dt: float) -> bool:
	f += 1
	if f < 5: return false
	var road: TrackRoad = main.get("road")
	var tl: TrackLights = main.get("track_lights")
	if road == null:
		print("no track loaded: run with -- --track=<T>"); print("track_lights: FAIL"); return true
	if f == 5:
		_street_check(road, tl)
		if tl.lamp_count() == 0 and not street_lit and street_file > 0:   # a day scene with street lamps only (CL1, TR2)
			print("no lamps on this day scene: nothing to drive"); print("track_lights: " + ("PASS" if fails == 0 else "FAIL")); return true
		_expect(tl.lamp_count() > 0, "%s: %d lamps loaded" % [road.track_name, tl.lamp_count()])
		if tl.lamp_count() == 0: print("track_lights: FAIL"); return true
		_placement(road)
		seg = maxi(tl.lamp_node[0] - 12, 0) if not road.closed else tl.lamp_node[0] - 12
		seg_end = tl.lamp_node[tl.lamp_node.size() - 1] + 30
		if road.track_name == "TR4": seg = 0; seg_end = 1024 + 30        # tubes 16-1012, barrels 440-832, the start, the tunnel over the wrap (1016 ... 15)
		if road.track_name == "TR6": dark_from = 345; seg_end = 420     # the mine without lamps from 325
		if road.track_name == "TR7": seg = 60; seg_end = 1024 + 47 + 30   # street lamps 72-1003, the hall over the wrap (1022 ... 47)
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
	_check_shadows(tl, seg, dt)
	if phase > 0: return _knock_test(road, tl)
	if tl.active > 0: lit_frames += 1
	var step := phase == 0 and node_t + dt >= NODE_TIME and node_f >= 1
	node_t += dt; node_f += 1
	if not nolights and lamp_nodes.has(road.node(seg)) and step:      # the last frame at the lamp's node
		for cls: Dictionary in lamp_nodes[road.node(seg)]:
			at_lamp_n += 1
			if _shines(tl, cls): at_lamp_lit += 1
			elif at_lamp_miss.size() < 8: at_lamp_miss.append(road.node(seg))
	_check_fire(tl)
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
		for p in TrackLights.POOL_SIZE:      # energy without the fade-in weight (the distance fade is 1 up to fade_near())
			var li := tl.pool_lamp[p]
			if li >= 0 and tl.pool[p].visible and tl.pool_w[p] > 0.0 and tl.lamp_class[li] == TrackLights.CLASSES.tunnel_truss:
				hall_max = maxf(hall_max, tl.pool[p].light_energy / tl.pool_w[p])
	if dark_from >= 0 and seg >= dark_from + 10:
		dark_n += 1
		if tl.active > 0 or tl.refl_n > 0 or tl.shadows > 0: dark_bad += 1
	if step:
		seg += 1; node_t = 0.0; node_f = 0
		main.call("_start_at", seg)
	if seg <= seg_end: return false
	if not prop_groups.is_empty() and phase == 0 and not nolights:
		phase = 1; return false
	_finish(road, tl)
	return true

## The search window ahead (TrackLights.update) reaches fade_far() along the road from every node: the node where it
## ends is at least fade_far() m of road ahead (or the road's end), and it stays within AHEAD_MAX.
func _window_check(road: TrackRoad) -> void:
	var tl: TrackLights = main.get("track_lights")
	var worst := 0
	for s in road.count:
		var ahead := 0.0; var k := s
		while ahead < TrackLights.fade_far() and k < s + TrackLights.AHEAD_MAX + 1:
			if not road.closed and k >= road.count: break
			ahead += tl.step_len[road.node(k)]; k += 1
		worst = maxi(worst, k - s)
	_expect(worst <= TrackLights.AHEAD_MAX, "search window: %.0f m of road ahead take at most %d nodes (AHEAD_MAX %d)" % [TrackLights.fade_far(), worst, TrackLights.AHEAD_MAX])

func _finish(road: TrackRoad, tl: TrackLights) -> void:
	_expect(tl.max_active <= TrackLights.POOL_SIZE, "at most %d lights with energy (max seen %d)" % [TrackLights.POOL_SIZE, tl.max_active])
	if nolights:
		_expect(lit_frames == 0, "--nolights: no light shone (%d frames lit)" % lit_frames)
		_expect(refl_frames == 0, "--nolights: the car reflected no light (%d frames)" % refl_frames)
	else:
		_expect(lit_frames > 20, "lights shone in the lamp stretch (%d frames lit)" % lit_frames)
		_expect(refl_frames > 20, "the car reflected lights in the lamp stretch (%d frames)" % refl_frames)
	for m: String in sh_msgs: print("     " + m)
	_expect(sh_bad == 0, "car shadows: at most %d (max seen %d), caster mask = car layer, above the threshold %.2f, the strongest at the car, no opacity jump (largest step %.2f of the allowed; %d bad frames)" % [
			TrackLights.shadow_count, sh_max, TrackLights.shadow_min, sh_jump, sh_bad])
	if nolights or TrackLights.shadow_count == 0: _expect(sh_frames == 0, "no car shadow without lights (%d frames)" % sh_frames)
	elif sh_el == 0:
		print("     no lit light reached the shadow threshold %.2f at the car (largest contribution %.3f): no car shadow expected" % [
				TrackLights.shadow_min, sh_best])
		_expect(sh_frames == 0, "no car shadow without a light above the threshold (%d frames)" % sh_frames)
	else:
		_expect(sh_el_on >= SHADOW_EL_SHARE * sh_el, "the car cast shadows from the lights where one reached the threshold %.2f at it (%d of %d frames; %d frames with a shadow, largest contribution %.3f)" % [
				TrackLights.shadow_min, sh_el_on, sh_el, sh_frames, sh_best])
	if road.track_name == "TR4" and not nolights and TrackLights.shadow_count > 0:
		_expect(tube_el > tube_n / 2 and tube_sh >= TUBE_SHADOW_SHARE * tube_el, "barrier tubes: a tube light holds a car shadow in %d of the %d frames with a tube above the threshold (%d frames, nodes %d ... %d); holders per frame mean %.1f, max %d, of them tubes mean %.1f" % [
				tube_sh, tube_el, tube_n, TUBE_FROM, TUBE_TO, float(tube_hold) / maxf(tube_n, 1), tube_hold_max, float(tube_tubes) / maxf(tube_n, 1)])
	if dark_from >= 0 and not nolights:
		_expect(dark_bad == 0, "no light, no car reflection and no car shadow from node %d on (mine without lamps; %d of %d frames lit)" % [dark_from + 10, dark_bad, dark_n])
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
	if not lamp_nodes.is_empty() and not nolights:
		_expect(at_lamp_lit == at_lamp_n, "street, fire, sign, tube and obelisk lamps: a light of the lamp's class shines at every lamp's node (%d of %d; missing at %s)" % [at_lamp_lit, at_lamp_n, at_lamp_miss])
	min_cut = tl.min_cut               # the pool's own cut while driving (TrackLights.update)
	print("pool: at most %d lamps in reach, %d ranked within fade_near (POOL_SIZE %d); nearest lamp left without a light ranked %.1f m (fade %.0f ... %.0f m); search window at most %d nodes" % [
			tl.max_wanted, tl.max_near, TrackLights.POOL_SIZE, min_cut, TrackLights.fade_near(), TrackLights.fade_far(), tl.max_window])
	_expect(min_cut >= TrackLights.fade_near() and tl.max_near <= TrackLights.POOL_SIZE, "pool: no lamp within fade_near left without a light")
	_window_check(road)
	if fire_n > 0 or _has_anim():
		_anim_table(road, tl)
		_alternation(road)
		_expect((fire_n > 0 or nolights) and fire_bad == 0, "animated lights: energy = class × gains × frame gain × flicker in [1 - flicker, 1], colour = the frame's (%d bad of %d)" % [fire_bad, fire_n])
	print("track_lights: " + ("PASS" if fails == 0 else "FAIL"))
