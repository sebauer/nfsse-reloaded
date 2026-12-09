## Debug drawing of the AI drivers' lines on the road (main.gd: panel "Show AI lines", `--ailines`), for every opponent
## of the race (main.gd _opponents()):
## - the racing line (AiDriver.line_off, m right of the node line) in green: a static mesh, rebuilt when the road, the
##   opponent's car or its line changes;
## - the anticipated path: the reference the driver steers to (AiDriver.ref_lateral_at: base = line + offset, lazy line
##   hold or racecraft plan lateral, + the merge's shift, clamped to the road) from the car to PATH_LEN m of line ahead,
##   redrawn every frame, coloured by what the driver does (kind(), 2026-12-09): cyan no plan, orange a pass, yellow
##   alongside (the side rule leaves a car room), red a defence, violet a blocked road (tight gap / gravel / push),
##   magenta a merge back (rejoin, gravel exit) without a plan.
## Both are flat ribbons a little above the virtual road's plane (TrackRoad.height of the segment) at the driver's own
## positions: the node line + the horizontal right vector (-cos h, sin h) x the lateral, interpolated along the segment
## as AiDriver does (pts, inputs()).
class_name AiLines
extends Node3D

const LIFT := 0.12                 # m above the road plane (the road_lines debug lines: 0.15)
const LINE_W := 0.25               # m: width of the racing line's ribbon
const PATH_W := 0.4                # m: width of the path's ribbon
const PATH_LEN := 150.0            # m of line ahead of the car
const PATH_STEP := 3.0             # m between the path's samples
const C_LINE := Color(0.1, 0.9, 0.2)
const C_PATH := Color(0.1, 0.85, 1.0)
const C_PASS := Color(1.0, 0.55, 0.05)
const C_SIDE := Color(1.0, 0.92, 0.1)
const C_DEFEND := Color(1.0, 0.12, 0.12)
const C_BLOCK := Color(0.55, 0.3, 1.0)
const C_MERGE := Color(1.0, 0.2, 0.9)
const KIND_NAMES := ["line", "pass", "alongside", "defend", "blocked road", "merge back"]
const KIND_COLORS := [C_PATH, C_PASS, C_SIDE, C_DEFEND, C_BLOCK, C_MERGE]

## A small legend of the colours for the HUD's bottom left corner (main.gd: shown with the lines).
static func legend() -> Control:
	var box := VBoxContainer.new(); box.add_theme_constant_override("separation", 0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var names := ["racing line"]; names.append_array(KIND_NAMES); names[1] = "path, no plan"
	var cols := [C_LINE]; cols.append_array(KIND_COLORS)
	for i in names.size():
		var row := HBoxContainer.new(); row.add_theme_constant_override("separation", 5)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sw := ColorRect.new(); sw.color = cols[i]; sw.custom_minimum_size = Vector2(14, 4)
		sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER; sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var l := Label.new(); l.text = names[i]; l.add_theme_font_size_override("font_size", 10)
		l.add_theme_color_override("font_outline_color", Color.BLACK); l.add_theme_constant_override("outline_size", 3)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(sw); row.add_child(l); box.add_child(row)
	box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 8)
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	return box

var _mat: StandardMaterial3D
var _lines := {}                   # Opponent -> [MeshInstance3D, road, car name, line_off copy]
var _path := MeshInstance3D.new()
var _imm := ImmediateMesh.new()

func _init() -> void:
	_mat = StandardMaterial3D.new()
	_mat.vertex_color_use_as_albedo = true
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_path.mesh = _imm; _path.material_override = _mat
	_path.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_path)

## Per drawn frame (main.gd, after the opponents' bodies are placed): `opps` = main.gd _opponents(). Hidden: nothing
## is built or drawn.
func update(opps: Array) -> void:
	_imm.clear_surfaces()
	# the racing lines: drop the ones of opponents that left, build new or changed ones
	for o in _lines.keys():
		if not is_instance_valid(o) or not o in opps or not visible:
			var mi: MeshInstance3D = _lines[o][0]
			mi.queue_free(); _lines.erase(o)
	if not visible: return
	for o: Opponent in opps:
		var ai := o.ai
		if ai.road == null or ai.line_off.size() != ai.road.count or ai.pts.size() != ai.road.count: continue
		var e: Array = _lines.get(o, [])
		if e.is_empty() or e[1] != ai.road or e[2] != o.car.car_name or e[3] != ai.line_off:
			if not e.is_empty(): (e[0] as MeshInstance3D).queue_free()
			var mi := _line_mesh(ai)
			add_child(mi)
			_lines[o] = [mi, ai.road, o.car.car_name, ai.line_off.duplicate()]
	# the anticipated paths
	var started := false
	for o: Opponent in opps:
		var ai := o.ai
		if ai.road == null or ai.pts.size() != ai.road.count: continue
		var col: Color = KIND_COLORS[kind(ai)]
		var prev := []
		for smp: Array in path_samples(ai):
			var pair := _pair(ai.road, smp[0], smp[1], PATH_W)
			if not prev.is_empty():
				if not started: _imm.surface_begin(Mesh.PRIMITIVE_TRIANGLES); started = true
				_quad(prev[0], prev[1], pair[0], pair[1], col)
			prev = pair
	if started: _imm.surface_end()

## The anticipated path of driver `ai` as drawn: [fractional node, reference lateral (m right of the node line)] from the
## car every PATH_STEP m of line up to PATH_LEN m (read only; also main.gd's drive log, "#path" lines).
static func path_samples(ai: AiDriver) -> Array:
	var r: Array = []
	var f := ai.car_f()
	var d := 0.0
	while d <= PATH_LEN:
		r.append([f, ai.ref_lateral_at(f)])
		if not ai.road.closed and f >= ai.road.count - 2: break
		f = AiRacecraft._f_ahead(ai, f, PATH_STEP)
		d += PATH_STEP
	return r

## What driver `ai` does (index into KIND_NAMES / KIND_COLORS): a blocked road (any stage, or the push plan) first,
## then the plan (pass, alongside = SIDE, defend), else a merge back, else the line.
static func kind(ai: AiDriver) -> int:
	var rc := ai.rc
	if rc.block > 0 or rc.plan == AiRacecraft.Plan.PUSH: return 4
	match rc.plan:
		AiRacecraft.Plan.PASS: return 1
		AiRacecraft.Plan.SIDE: return 2
		AiRacecraft.Plan.DEFEND: return 3
	return 5 if ai.rj_len > 0.0 else 0

## Short text for the panel: the kind, a defence's reason (AiRacecraft.def_why) and door.
static func kind_text(ai: AiDriver) -> String:
	var k := kind(ai)
	if k == 3: return "%s (%s, door %.2f m)" % [KIND_NAMES[k], ai.rc.def_why, ai.rc.def_d]
	if k == 4 and ai.rc.block > 0: return "%s: %s" % [KIND_NAMES[k], AiRacecraft.BLOCK_NAMES[ai.rc.block]]
	return KIND_NAMES[k]

## The static racing line of driver `ai`: one quad per segment of the node line.
func _line_mesh(ai: AiDriver) -> MeshInstance3D:
	var r := ai.road
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var last := r.count if r.closed else r.count - 1
	var prev := _pair(r, 0.0, ai.line_off[0], LINE_W)
	for i in last:
		var j := r.node(i + 1)
		# the segment's own plane at both ends (the next node's lateral at u = 1 of segment i)
		var nxt := _pair(r, float(i) + 0.999, ai.line_off[j], LINE_W)
		for v in [prev[0], prev[1], nxt[0], prev[1], nxt[1], nxt[0]]:
			st.set_color(C_LINE); st.add_vertex(v)
		prev = _pair(r, float(i + 1), ai.line_off[j], LINE_W)
	var mi := MeshInstance3D.new(); mi.mesh = st.commit(); mi.material_override = _mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

## The ribbon's two edge points (width w) at fractional node f, road lateral `lat` (m right of the node line).
static func _pair(r: TrackRoad, f: float, lat: float, w: float) -> Array:
	return [_point(r, f, lat - w * 0.5), _point(r, f, lat + w * 0.5)]

## World point at fractional node f, lateral `lat`: the node line + the horizontal right vector x lat at both nodes,
## interpolated along the segment (AiDriver pts / inputs()), at the segment's road plane + LIFT.
static func _point(r: TrackRoad, f: float, lat: float) -> Vector3:
	var i := int(floorf(f)); var u := f - floorf(f)
	var a := r.pos[r.node(i)]; var b := r.pos[r.node(i + 1)]
	var ha := r.heading[r.node(i)]; var hb := r.heading[r.node(i + 1)]
	var pa := Vector2(a.x, a.z) + Vector2(-cos(ha), sin(ha)) * lat
	var pb := Vector2(b.x, b.z) + Vector2(-cos(hb), sin(hb)) * lat
	var p := pa.lerp(pb, u)
	return Vector3(p.x, r.height(i, p) + LIFT, p.y)

func _quad(a0: Vector3, a1: Vector3, b0: Vector3, b1: Vector3, col: Color) -> void:
	for v in [a0, a1, b0, a1, b1, b0]:
		_imm.surface_set_color(col); _imm.surface_add_vertex(v)
