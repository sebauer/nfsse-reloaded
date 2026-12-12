extends SceneTree
# Particle effects (particles.gd, CarParticles): which emitters a car's state drives. Cheap, no renderer needed.
#   slide:   AL1 node 150 on the tarmac, rear axle forced to skid (slide 120, 25 m/s): rear smoke only, no dust / snow;
#            through draw(): two smoke emitters emit, none after the slide ends
#   tarmac:  AL1 straight from node 150 at 3 m right, 100 km/h, 3 s after 1 s to settle: no emitter at all
#   shoulder: the same drive steered onto the AL1 shoulder from node 210 (as shoulder_drive.gd): dust and stones, no snow
#   snow:    AL3 (glb loaded): snow shoulders found (the strip textures); a drive onto a snow shoulder sprays snow, no dust
# Prints the sums; --check: PASS / FAIL.
const SETTLE := 30

func _rates(fx: CarParticles, car: CarModel, road: TrackRoad, sums: Dictionary) -> void:
	var t := Transform3D(car.render_basis(car.render_heading()),
			Vector3(car.render_pos().x, car.render_height(), car.render_pos().y))
	for r in CarParticles.wheel_rates(car, road, t, null, fx.snow):
		for k in ["smoke", "dust", "grit", "snow"]: sums[k] += float(r[k])

func _drive(fx: CarParticles, car: CarModel, road: TrackRoad, seg0: int, sw: int, lat_t: float, side_out: bool) -> Dictionary:
	car.reset()
	var s := road.start(seg0, 3.0)
	var fwd := Vector2(sin(s.heading), cos(s.heading))
	car.heading = s.heading; car.segment = s.segment; car.pos = s.pos + fwd * 3.0
	car.place_on_road(); car.vel = fwd * 100.0 / 3.6; car.yaw = 0.0; car.steer = 0.0; car.surface = 0
	car.prev_pos = car.pos; car.prev_heading = car.heading; car.prev_height = car.height
	var sums := {"smoke": 0.0, "dust": 0.0, "grit": 0.0, "snow": 0.0, "out": 0}
	for i in SETTLE + 90:
		var look := 3 + int(car.v_long / 4.0)
		var ori := -road.heading[road.node(car.segment + look)]
		var he := wrapf((ori + car.heading) * 256.0 / TAU, -128.0, 128.0)
		var lt := lat_t if car.segment >= sw else 3.0
		var l := road.lateral(car.segment, car.pos) - lt
		car.steer = -clampf(he - l * 1.5, -27.0, 27.0)
		car._tick(0.5, 0.0, 0.0)
		if i < SETTLE: continue                 # the start from the placed state settles first
		if car.surface != 0: sums.out += 1
		_rates(fx, car, road, sums)
	return sums

func _init() -> void:
	var check := "--check" in OS.get_cmdline_user_args()
	var fx := CarParticles.new(); root.add_child(fx)
	var car := CarModel.new()
	car.steer_input = false; car.ramp_pedals = false; car.start_in_gear = true
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json")))
	var al1 := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	car.set_track(al1); fx.load_track(al1, null)
	# forced slide on the tarmac
	car.reset()
	var s := al1.start(150, 3.0)
	car.heading = s.heading; car.segment = s.segment; car.pos = s.pos; car.place_on_road()
	car.prev_pos = car.pos; car.prev_heading = car.heading; car.prev_height = car.height
	car.vel = Vector2(sin(s.heading), cos(s.heading)) * 25.0
	car.slide_r = 120.0; car.skid_r = true; car.slide_f = 0.0; car.skid_f = false
	var slide := {"smoke": 0.0, "dust": 0.0, "grit": 0.0, "snow": 0.0}
	_rates(fx, car, al1, slide)
	var t := Transform3D(car.render_basis(car.render_heading()),
			Vector3(car.render_pos().x, car.render_height(), car.render_pos().y))
	fx.draw("player", t, null, car, al1)
	var em_slide := fx.emitting_count("player", "smoke")
	car.slide_r = 0.0; car.skid_r = false
	fx.draw("player", t, null, car, al1)
	var em_after := fx.emitting_count("player")
	var ok_slide: bool = slide.smoke > 0.5 and slide.dust == 0.0 and slide.snow == 0.0 and em_slide == 2 and em_after == 0
	# clean tarmac, steady speed
	var tar := _drive(fx, car, al1, 150, 100000, 3.0, false)
	var ok_tar: bool = tar.smoke == 0.0 and tar.dust == 0.0 and tar.grit == 0.0 and tar.snow == 0.0
	# AL1 shoulder
	var sh := _drive(fx, car, al1, 150, 160, 12.5, true)
	var ok_sh: bool = sh.out > 0 and sh.dust > 1.0 and sh.grit > 0.5 and sh.snow == 0.0
	# AL3 snow
	var al3 := TrackRoad.load_json("res://tracks/AL3/AL3_road.json")
	var model: Node = (load("res://tracks/AL3/AL3.glb") as PackedScene).instantiate()     # as main.gd _load_glb
	fx.load_track(al3, model)
	var chunks := fx.snow.size()
	# a stretch whose right shoulder is snow for 40 nodes and gravel / snow with a shoulder surface
	var seg0 := -1
	for c in range(10, al3.count / 4 - 20):
		var all := true
		for k in 12:
			if not (int(fx.snow.get(c + k, 0)) & 2) or al3.surface_r[(c + k) * 4] == 0: all = false; break
		if all: seg0 = c * 4; break
	car.set_track(al3)
	var sn := _drive(fx, car, al3, seg0, seg0 + 8, al3.verge_r[seg0 + 8] + 4.5, true) if seg0 >= 0 else {"out": 0, "snow": 0.0, "dust": 0.0, "grit": 0.0, "smoke": 0.0}
	var ok_snow: bool = chunks > 100 and sn.out > 0 and sn.snow > 1.0 and sn.dust == 0.0 and sn.grit == 0.0
	var al1_snow := CarParticles.snow_chunks(model, "AL1").size()     # the AL3 model under AL1's table: none
	ok_snow = ok_snow and al1_snow == 0
	if model != null: model.free()
	var ok := ok_slide and ok_tar and ok_sh and ok_snow
	print("particles: %s (slide %s smoke %.2f dust %.2f, emitters %d -> %d; tarmac %s smoke %.1f dust %.1f; shoulder %s %d ticks out, dust %.1f grit %.1f snow %.1f; snow %s %d chunks, from node %d %d ticks out, snow %.1f dust %.1f)" % [
		"PASS" if ok else "FAIL", ok_slide, slide.smoke, slide.dust, em_slide, em_after, ok_tar, tar.smoke, tar.dust, ok_sh, sh.out, sh.dust,
		sh.grit, sh.snow, ok_snow, chunks, seg0, sn.out, sn.snow, sn.dust])
	fx.free()
	quit(0 if ok or not check else 1)
