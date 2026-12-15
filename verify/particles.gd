extends SceneTree
# Smoke sources (smoke_source.gd) and the slip-distance emission of the renderer (particles.gd). Cheap, no renderer.
#   slide:     AL1 node 150 on the tarmac, rear axle forced to skid (slide 120, 25 m/s) without lock, wheelspin or
#              spin: no smoke at all (an ordinary slide does not smoke)
#   wheelspin: standing in first gear, the engine 20 m/s ahead of the road (a full burnout), 1 s through step(): smoke
#              from the two driven (rear) wheels only, the tyre heat builds up (> 0.75 after 1 s); 5 m/s of slip (light
#              wheelspin): at most a thin haze (smoke amount = sum of strength x dt below 1/20 of the burnout's, puffs
#              below 1/5); after the burnout, 2 s without wheelspin: no puffs, the heat decays (< 0.6 x)
#   lock:      on AL1, full brake (Viper: no ABS) for 5 ticks from 140 and from 25 km/h: both axles locked, then 1 s of
#              braking through step(): at 140 km/h heavy smoke, at 25 km/h almost none (amount below 1/30 of it)
#   hard spin: 15 m/s at 45 deg rear slip angle: friction power at the rear above POWER_MIN, smoke from the rear
#              wheels; 20 deg: no power, none
#   crash:     crashed, the body still: on its roof -> crash smoke (through step(): puffs emitted), on its wheels ->
#              none, on its roof at 10 m/s -> none, on its side -> yes; the Viper's CFM `smok` point is found
#   tarmac:    AL1 straight from node 150 at 3 m right, 100 km/h, 3 s after 1 s to settle: no source at all
#   shoulder:  the same drive steered onto the AL1 shoulder from node 160: dust and stones, no snow; dust puffs emitted;
#              the puffs' base is the drawn terrain under the wheel (TrackSurfaces found a strip for >= 90 % of the
#              loose-ground wheel frames; the mean |terrain - contact point| is printed); the same at 30 km/h (held):
#              dust per shoulder tick under 1/3 of the 100 km/h drive's in puffs and 1/6 in strength (= opacity and
#              rate of the puffs: dust scales with the speed, almost none when slow)
#   dryness:   the same AL1 shoulder drive with the road named TR1 (a desert track): the dust strength x exactly
#              dust_dry(TR1) / dust_dry(AL1) (> 2), more dust puffs; TR1 / TR5 / TR6 full dryness, AL* below CL / default
#   snow:      AL3: TrackSurfaces finds snow 4.5 m beyond the right verge on > 100 chunks; a drive onto a snow shoulder
#              throws snow grains (no dust, no stones, no snow puffs: the powder veil is off by default), its base on
#              the terrain as above; every grain's flight (the process shader's motion, integrated here) comes down on
#              its ground plane (shared by its burst) at a point where the drawn terrain (TrackSurfaces.lookup) lies within 5 cm of that plane
#              for >= 95 % of the grains over terrain (the old plane through the wheel's base is printed for comparison)
#   budget:    the shared budget (CarParticles.share_budget) for 8 cars wanting 600 puffs/s each at different LODs: the
#              total stays within BUDGET_RATE, no car above CAR_RATE x its LOD, a near car gets more than a far one,
#              a car wanting little gets all of it; a burnout thinned to 1/4 of its rate emits about 1/4 of the puffs
# Prints the sums; --check: PASS / FAIL.
const SETTLE := 30
const DT := 1.0 / 60.0

func _xf(car: CarModel) -> Transform3D:
	return Transform3D(car.render_basis(car.render_heading()),
			Vector3(car.render_pos().x, car.render_height(), car.render_pos().y))

func _rates(fx: CarParticles, car: CarModel, road: TrackRoad, sums: Dictionary) -> void:
	for r in SmokeSource.wheel_sources(car, road, _xf(car), null, fx.surfaces):
		for k in ["smoke", "dust", "grit", "snow"]: sums[k] += float(r[k])
		if sums.has("loose") and float(r.dust) + float(r.snow) > 0.0:
			sums.loose += 1
			if int(r.surface) >= 0 and int(r.surface) != TrackSurfaces.CLEAR:
				sums.found += 1; sums.dy += absf((r.base as Vector3).y - (r.pos as Vector3).y)

## Smoke per axle: [front sum, rear sum].
func _smoke(fx: CarParticles, car: CarModel, road: TrackRoad) -> Vector2:
	var s := Vector2.ZERO
	for r in SmokeSource.wheel_sources(car, road, _xf(car), null, fx.surfaces):
		if r.front: s.x += float(r.smoke)
		else: s.y += float(r.smoke)
	return s

func _place(car: CarModel, road: TrackRoad, node: int, v: float) -> void:
	car.reset()
	var s := road.start(node, 3.0)
	car.heading = s.heading; car.segment = s.segment; car.pos = s.pos; car.place_on_road()
	car.prev_pos = car.pos; car.prev_heading = car.heading; car.prev_height = car.height
	car.vel = Vector2(sin(s.heading), cos(s.heading)) * v
	car.v_long = v; car.v_lat = 0.0; car.yaw = 0.0
	car.locked_f = false; car.locked_r = false; car.wheelspin = false      # reset() leaves the last tick's flags

## `frames` calls of step() with the car's state as it is (ticking it with full brake every second frame if `brake`):
## [smoke puffs, smoke amount (sum of the wheels' strength x dt), rear tyre heat, front tyre heat].
func _smoke_run(fx: CarParticles, key: String, car: CarModel, road: TrackRoad, frames: int, brake := false) -> Array:
	var n0: int = fx.emitted(key).smoke
	var amount := 0.0
	for i in frames:
		if brake and i % 2 == 0: car._tick(0.0, 1.0, 0.0)
		fx.step(key, _xf(car), null, car, road, DT)
		amount += float(fx.last[key].smoke) * DT
	var h: Array = fx.heats[key].axle
	return [int(fx.emitted(key).smoke) - n0, amount, h[1], h[0]]

## Puffs of `effect` emitted by `frames` calls of step() with the car's state as it is.
func _emit(fx: CarParticles, key: String, car: CarModel, road: TrackRoad, frames: int, effect: String) -> int:
	var n0: int = fx.emitted(key)[effect]
	for i in frames: fx.step(key, _xf(car), null, car, road, DT)
	return int(fx.emitted(key)[effect]) - n0

## A drive from node seg0 at v_kmh, steered to lat_t m from the centre line from node sw on; hold: the speed held
## (throttle by the error), else half throttle.
func _drive(fx: CarParticles, car: CarModel, road: TrackRoad, seg0: int, sw: int, lat_t: float, v_kmh := 100.0,
		hold := false) -> Dictionary:
	car.reset()
	var s := road.start(seg0, 3.0)
	var fwd := Vector2(sin(s.heading), cos(s.heading))
	car.heading = s.heading; car.segment = s.segment; car.pos = s.pos + fwd * 3.0
	car.place_on_road(); car.vel = fwd * v_kmh / 3.6; car.yaw = 0.0; car.steer = 0.0; car.surface = 0
	car.prev_pos = car.pos; car.prev_heading = car.heading; car.prev_height = car.height
	var sums := {"smoke": 0.0, "dust": 0.0, "grit": 0.0, "snow": 0.0, "out": 0, "loose": 0, "found": 0, "dy": 0.0}
	var key := "drive%d" % seg0
	var e0 := fx.emitted(key)
	for i in SETTLE + 90:
		var look := 3 + int(car.v_long / 4.0)
		var ori := -road.heading[road.node(car.segment + look)]
		var he := wrapf((ori + car.heading) * 256.0 / TAU, -128.0, 128.0)
		var lt := lat_t if car.segment >= sw else 3.0
		var l := road.lateral(car.segment, car.pos) - lt
		car.steer = -clampf(he - l * 1.5, -27.0, 27.0)
		car._tick(clampf((v_kmh / 3.6 - car.v_long) * 0.5, 0.0, 1.0) if hold else 0.5, 0.0, 0.0)
		if i < SETTLE: continue                 # the start from the placed state settles first
		if car.surface != 0: sums.out += 1
		_rates(fx, car, road, sums)
		for f in 2: fx.step(key, _xf(car), null, car, road, DT)   # two drawn frames per tick
	var e1 := fx.emitted(key)
	for k in ["smoke", "dust", "powder", "grains"]: sums["n_" + k] = int(e1[k]) - int(e0.get(k, 0))
	fx.end(key)
	return sums

## A logged grain's flight (fx/grain_process.gdshader: gravity, drag, the landing test; 60 fps) down to its ground
## plane; at the landing point the terrain lookup: [found, |plane - terrain| m, |base plane - terrain| m].
func _grain_land(e: Dictionary, surf: TrackSurfaces) -> Array:
	var p: Vector3 = e.p
	var v: Vector3 = e.v
	var pl: Array = e.plane
	var bp: Array = e.base
	var rest := 0.25 * float(e.size)
	var t := 0.0
	while t < CarParticles.GRAIN_LIFE:
		var gy: float = float(pl[0]) + float(pl[1]) * p.x + float(pl[2]) * p.z
		v.y -= 9.8 * DT
		v *= exp(-CarParticles.GRAIN_DRAG * DT)
		if p.y < gy + rest and v.y < 0.0: break
		p += v * DT; t += DT
	var gy: float = float(pl[0]) + float(pl[1]) * p.x + float(pl[2]) * p.z
	var k := surf.lookup(int(e.seg), Vector3(p.x, gy, p.z))
	if k < 0 or k == TrackSurfaces.CLEAR or t >= CarParticles.GRAIN_LIFE: return [false, 0.0, 0.0]
	var by: float = float(bp[0]) + float(bp[1]) * p.x + float(bp[2]) * p.z
	return [true, absf(gy - surf.hit_y), absf(by - surf.hit_y)]

func _init() -> void:
	var check := "--check" in OS.get_cmdline_user_args()
	var fx := CarParticles.new(); root.add_child(fx)
	var car := CarModel.new()
	car.steer_input = false; car.ramp_pedals = false; car.start_in_gear = true
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json")))
	var al1 := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	car.set_track(al1); fx.load_track(al1)
	# an ordinary slide on the tarmac: no smoke
	_place(car, al1, 150, 25.0)
	car.slide_r = 120.0; car.skid_r = true; car.slide_f = 0.0; car.skid_f = false
	var slide := {"smoke": 0.0, "dust": 0.0, "grit": 0.0, "snow": 0.0}
	_rates(fx, car, al1, slide)
	var ok_slide: bool = slide.smoke == 0.0 and slide.dust == 0.0 and slide.snow == 0.0
	# standing burnout in first gear: the rear (driven) wheels smoke, more and more as the tyres heat up; light
	# wheelspin: at most a thin haze
	_place(car, al1, 150, 0.0)
	car.slide_r = 0.0; car.skid_r = false
	car.gear = 0; car.rpm = int(20.0 * car._rpm_per_mps(0)); car.wheelspin = true
	var spin := _smoke(fx, car, al1)
	var burn := _smoke_run(fx, "spin", car, al1, 60)
	car.wheelspin = false
	var cool := _smoke_run(fx, "spin", car, al1, 120)
	car.wheelspin = true; car.rpm = int(5.0 * car._rpm_per_mps(0))
	var light := _smoke_run(fx, "light", car, al1, 60)
	car.wheelspin = false
	var ok_spin: bool = spin.x == 0.0 and burn[0] > 100 and burn[2] > 0.75 and burn[3] == 0.0 \
			and light[1] < burn[1] / 20.0 and light[0] < burn[0] / 5 and cool[0] == 0 and cool[2] < burn[2] * 0.6
	# full brake (Viper: no ABS): locked wheels; heavy smoke at 140 km/h, almost none at 25 km/h
	var lk := []
	for kmh in [140.0, 25.0]:
		_place(car, al1, 150, kmh / 3.6)
		car.gear = 0; car.clutch = true
		for i in 5: car._tick(0.0, 1.0, 0.0)
		var locked := car.locked_f and car.locked_r
		lk.append([locked, _smoke_run(fx, "lock%d" % kmh, car, al1, 60, true)])
	var ok_lock: bool = lk[0][0] and lk[1][0] and lk[0][1][0] > 100 and lk[0][1][1] > 0.5 \
			and lk[1][1][1] < lk[0][1][1] / 30.0
	# a hard spin: 45 deg at the rear axle at 15 m/s smokes, 20 deg does not
	_place(car, al1, 150, 15.0)
	car.v_long = 15.0 * cos(deg_to_rad(45.0)); car.v_lat = 15.0 * sin(deg_to_rad(45.0))
	var hard := _smoke(fx, car, al1)
	var hard_deg := SmokeSource.rear_slip_deg(car)
	var hard_p := SmokeSource.axle_power(car, false)
	car.v_long = 15.0 * cos(deg_to_rad(20.0)); car.v_lat = 15.0 * sin(deg_to_rad(20.0))
	var soft := _smoke(fx, car, al1)
	var soft_p := SmokeSource.axle_power(car, false)
	var ok_hard: bool = hard.x == 0.0 and hard.y > 0.0 and hard_p > SmokeSource.POWER_MIN and absf(hard_deg - 45.0) < 0.5 \
			and soft == Vector2.ZERO and soft_p == 0.0
	# crash smoke: on the roof yes, on the wheels no, still moving no
	_place(car, al1, 150, 0.0)
	car.crashed = true; car.crash.vel = Vector3.ZERO
	car.crash.set_reloaded_basis(Basis(Vector3.BACK, PI))                  # on its roof
	car.crash_basis = car.crash.reloaded_basis(); car.prev_crash_basis = car.crash_basis
	car.crash_pos = Vector3(car.pos.x, car.height, car.pos.y); car.prev_crash_pos = car.crash_pos
	var roof := SmokeSource.crash_rate(car)
	var n_crash := _emit(fx, "crash", car, al1, 60, "crash")
	car.crash.vel = Vector3(6.0, 2.0, 2.0)
	var roof_fast := SmokeSource.crash_rate(car)
	car.crash.vel = Vector3.ZERO
	car.crash.set_reloaded_basis(Basis())                                  # on its wheels
	var wheels := SmokeSource.crash_rate(car)
	car.crash.set_reloaded_basis(Basis(Vector3.BACK, PI / 2.0))           # on its side
	var side := SmokeSource.crash_rate(car)
	car.crashed = false
	var mesh := CarMesh.create("DVIPER")
	var sp := SmokeSource.smoke_point(mesh, car)
	var sp_box := SmokeSource.smoke_point(null, car)
	var has_mesh := mesh != null
	if has_mesh: mesh.free()
	var ok_crash: bool = roof == 1.0 and absf(n_crash - CarParticles.CRASH_RATE) <= 2.0 and roof_fast == 0.0 \
			and wheels == 0.0 and side == 1.0 and has_mesh and absf(sp.y - 106.0 / 128.0) < 0.01 and sp.z > 1.0 and sp_box.y > 0.5
	# clean tarmac, steady speed
	var tar := _drive(fx, car, al1, 150, 100000, 3.0)
	var ok_tar: bool = tar.smoke == 0.0 and tar.dust == 0.0 and tar.grit == 0.0 and tar.snow == 0.0 and tar.n_smoke == 0
	# AL1 shoulder
	var sh := _drive(fx, car, al1, 150, 160, 12.5)
	var slow := _drive(fx, car, al1, 150, 152, 12.5, 30.0, true)
	var dust_fast := float(sh.n_dust) / maxf(sh.out, 1)
	var dust_slow := float(slow.n_dust) / maxf(slow.out, 1)
	var str_fast := float(sh.dust) / maxf(sh.loose, 1)
	var str_slow := float(slow.dust) / maxf(slow.loose, 1)
	var ok_sh: bool = sh.out > 0 and sh.dust > 1.0 and sh.grit > 0.5 and sh.snow == 0.0 and sh.n_dust > 5 \
			and sh.n_grains == 0 and sh.n_powder == 0 and sh.found >= 0.9 * sh.loose and sh.loose > 0 \
			and slow.out > 20 and dust_slow < dust_fast / 3.0 and str_slow < str_fast / 6.0
	# dryness: the same drive named TR1
	al1.track_name = "TR1"
	var shd := _drive(fx, car, al1, 150, 160, 12.5)
	al1.track_name = "AL1"
	var dry_k := SmokeSource.dust_dry("TR1") / SmokeSource.dust_dry("AL1")
	var ok_dry: bool = dry_k > 2.0 and absf(float(shd.dust) / maxf(sh.dust, 1e-6) - dry_k) < 0.02 * dry_k \
			and shd.n_dust > sh.n_dust and SmokeSource.dust_dry("TR5") == 1.0 and SmokeSource.dust_dry("TR6") == 1.0 \
			and SmokeSource.dust_dry("AL2") < SmokeSource.dust_dry("CL1") and SmokeSource.dust_dry("AL3") < SmokeSource.dust_dry("CY1")
	# AL3 snow
	var al3 := TrackRoad.load_json("res://tracks/AL3/AL3_road.json")
	fx.load_track(al3)
	var surf: TrackSurfaces = fx.surfaces
	var snow_r := {}                  # chunk -> TrackSurfaces finds snow 4.5 m beyond its right verge
	if surf != null:
		for c in al3.count / 4:
			var sg := c * 4 + 2
			var q: Vector2 = al3.start(sg, al3.verge_r[sg] + 4.5).pos
			if al3.lateral(sg, q) < 0.0: q = al3.start(sg, -al3.verge_r[sg] - 4.5).pos
			if surf.lookup(sg, Vector3(q.x, al3.height(sg, q), q.y)) == TrackSurfaces.SNOW: snow_r[c] = true
	var chunks := snow_r.size()
	# a stretch whose right shoulder is snow for 12 chunks with a shoulder surface
	var seg0 := -1
	for c in range(10, al3.count / 4 - 20):
		var all := true
		for k in 12:
			if not snow_r.has(c + k) or al3.surface_r[(c + k) * 4] == 0: all = false; break
		if all: seg0 = c * 4; break
	car.set_track(al3)
	fx.log_grains = true; fx.grain_log.clear()
	var sn := _drive(fx, car, al3, seg0, seg0 + 8, al3.verge_r[seg0 + 8] + 4.5) if seg0 >= 0 else {"out": 0, "snow": 0.0, "dust": 0.0, "grit": 0.0, "smoke": 0.0, "n_dust": 0, "n_powder": 0, "n_grains": 0, "loose": 0, "found": 0, "dy": 0.0}
	fx.log_grains = false
	var land := [0, 0, 0.0, 0.0, 0, 0.0, 0.0]   # grains over terrain, within 5 cm, error sum, base plane's, all, max, base max
	for e in fx.grain_log:
		var lr := _grain_land(e, surf)
		land[4] += 1
		if not lr[0]: continue
		land[0] += 1; land[2] += lr[1]; land[3] += lr[2]
		if lr[1] < 0.05: land[1] += 1
		land[5] = maxf(land[5], lr[1]); land[6] = maxf(land[6], lr[2])
	var ok_land: bool = land[0] > 20 and land[0] >= 0.8 * land[4] and land[1] >= 0.95 * land[0]
	var ok_snow: bool = ok_land and chunks > 100 and sn.out > 0 and sn.snow > 1.0 and sn.dust == 0.0 and sn.grit == 0.0 and sn.n_grains > 20 \
			and sn.n_powder == 0 and sn.n_dust == 0 and sn.found >= 0.9 * sn.loose and sn.loose > 0
	# the shared budget: 8 cars at LODs 1 ... 0.08, all wanting the most but one that wants 20 puffs/s
	var bfx := CarParticles.new()
	var lods := [1.0, 1.0, 0.8, 0.6, 0.45, 0.33, 0.2, 0.08]
	for i in lods.size():
		bfx.cars["c%d" % i] = {"lod": lods[i], "demand": 20.0 if i == 1 else 2000.0, "allow": 0.0}
	bfx.share_budget()
	var b_sum := 0.0
	var ok_budget := true
	for i in lods.size():
		var al: float = bfx.cars["c%d" % i].allow
		b_sum += minf(al, float(bfx.cars["c%d" % i].demand))
		if al > CarParticles.CAR_RATE * lods[i] + 0.01: ok_budget = false
	ok_budget = ok_budget and b_sum <= CarParticles.BUDGET_RATE + 0.5 and b_sum > 0.95 * CarParticles.BUDGET_RATE \
			and bfx.cars.c1.allow >= 20.0 and bfx.cars.c0.allow > bfx.cars.c5.allow
	bfx.free()
	# a standing burnout (as above, hot tyres) with its allowance cut to a quarter of its demand
	_place(car, al1, 150, 0.0)
	car.gear = 0; car.rpm = int(20.0 * car._rpm_per_mps(0)); car.wheelspin = true
	var full := _smoke_run(fx, "bfull", car, al1, 60)
	var want: float = fx.cars.bfull.demand
	fx.step("bthin", _xf(car), null, car, al1, DT)      # created, then limited
	fx.heats.bthin.axle = fx.heats.bfull.axle.duplicate()
	var n_thin := 0
	for i in 60:
		fx.cars.bthin.allow = want / 4.0
		n_thin += _smoke_run(fx, "bthin", car, al1, 1)[0]
	car.wheelspin = false
	ok_budget = ok_budget and absf(float(n_thin) / maxf(full[0], 1) - 0.25) < 0.08
	var ok := ok_slide and ok_spin and ok_lock and ok_hard and ok_crash and ok_tar and ok_sh and ok_dry and ok_snow and ok_budget
	print(("particles: %s (slide %s smoke %.2f; wheelspin %s smoke f %.2f r %.2f, 1 s at 20 m/s %d puffs amount %.3f heat %.2f, " +
		"2 s after %d puffs heat %.2f, 1 s at 5 m/s %d puffs amount %.4f (ratio %.3f); " +
		"lock %s 140 km/h %d puffs amount %.3f heat f %.2f, 25 km/h %d puffs amount %.4f (ratio %.3f); " +
		"hard spin %s %.1f deg r %.2f (%.0f W/kg), 20 deg %.2f; crash %s roof %.0f (%d puffs/s) fast %.0f wheels %.0f side %.0f, smok %s; " +
		"tarmac %s smoke %.1f dust %.1f; shoulder %s %d ticks out, dust %.1f grit %.1f snow %.1f, %d dust puffs, terrain %d of %d (mean dy %.2f m), " +
		"dust per tick out 100 km/h %.2f puffs strength %.2f, 30 km/h %.2f puffs strength %.3f (%d ticks out); " +
		"dryness %s as TR1 dust x %.2f (expected %.2f), %d puffs; " +
		"snow %s %d chunks, from node %d %d ticks out, snow %.1f dust %.1f, %d grains, %d powder puffs, terrain %d of %d (mean dy %.2f m), " +
		"landing %s %d of %d grains over terrain, %d within 5 cm, mean %.3f max %.3f m (base plane %.3f max %.3f m); " +
		"budget %s 8 cars %.0f of %.0f puffs/s, burnout %d puffs/s, at 1/4 %d)") % [
		"PASS" if ok else "FAIL", ok_slide, slide.smoke, ok_spin, spin.x, spin.y, burn[0], burn[1], burn[2],
		cool[0], cool[2], light[0], light[1], light[1] / maxf(burn[1], 1e-6),
		ok_lock, lk[0][1][0], lk[0][1][1], lk[0][1][3], lk[1][1][0], lk[1][1][1], lk[1][1][1] / maxf(lk[0][1][1], 1e-6),
		ok_hard, hard_deg, hard.y, hard_p, soft.y, ok_crash, roof, n_crash, roof_fast, wheels, side, sp,
		ok_tar, tar.smoke, tar.dust, ok_sh, sh.out, sh.dust, sh.grit, sh.snow, sh.n_dust, sh.found, sh.loose,
		sh.dy / maxf(sh.found, 1), dust_fast, str_fast, dust_slow, str_slow, slow.out,
		ok_dry, float(shd.dust) / maxf(sh.dust, 1e-6), dry_k, shd.n_dust, ok_snow, chunks, seg0, sn.out, sn.snow, sn.dust,
		sn.n_grains, sn.n_powder, sn.found, sn.loose,
		sn.dy / maxf(sn.found, 1), ok_land, land[0], land[4], land[1], land[2] / maxf(land[0], 1), land[5], land[3] / maxf(land[0], 1), land[6], ok_budget, b_sum, CarParticles.BUDGET_RATE,
		full[0], n_thin])
	fx.free()
	quit(0 if ok or not check else 1)
