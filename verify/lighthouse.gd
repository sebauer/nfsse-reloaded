extends SceneTree
## Cheap checks of the lighthouse beam (lighthouse.gd, LIGHT_SCENE "lighthouse"):
##   1. only CL3 and its variant have the entry (no node, no cost elsewhere);
##   2. the beam heading is continuous in time and turns 360 degrees per period;
##   3. the lantern found in CL3's model lies on the lighthouse prop (inside its box, in the upper part, on the axis);
##   4. set_enabled(false) hides beams, flash and spots.
## Run: Godot --headless --path . -s res://verify/lighthouse.gd

var checks := 0
var failed := 0

func _expect(ok: bool, msg: String) -> void:
	checks += 1
	if not ok: failed += 1; print("FAIL ", msg)

func _init() -> void:
	# 1
	var with: Array[String] = []
	for key: String in SceneLight.LIGHT_SCENE.keys():
		var t := key.get_slice("/", 0); var v := key.get_slice("/", 1) if key.contains("/") else ""
		if not Lighthouse.settings(SceneLight.light_scene(t, v)).is_empty(): with.append(key)
	_expect(with == ["CL3", "CL3/T"] or with == ["CL3/T", "CL3"], "lighthouse entries: %s" % [with])
	for t in ["AL1", "TR3", "TR4", "CL1", "CL2"]:
		_expect(Lighthouse.settings(SceneLight.light_scene(t, "")).is_empty(), "%s has a lighthouse" % t)
		_expect(Lighthouse.settings(SceneLight.light_scene(t, "T")).is_empty(), "%s/T has a lighthouse" % t)
	# 2
	for key in ["CL3", "CL3/T"]:
		var p := Lighthouse.settings(SceneLight.light_scene("CL3", "T" if key.contains("/") else ""))
		var per := float(p.period); var prev := Lighthouse.beam_angle(0.0, per); var worst := 0.0; var total := 0.0
		for i in range(1, 2001):
			var a := Lighthouse.beam_angle(i * per / 1000.0, per)
			var da := wrapf(a - prev, -PI, PI)
			worst = maxf(worst, absf(da)); total += da; prev = a
		_expect(absf(worst - TAU / 1000.0) < 1e-4, "%s: beam step %f per 1/1000 period" % [key, worst])
		_expect(absf(total - 2.0 * TAU) < 1e-3, "%s: two periods turn %f rad, want 4 pi" % [key, total])
	# 3
	var root := (load("res://tracks/CL3/CL3.glb") as PackedScene).instantiate() as Node3D
	root.rotation.y = PI / 2.0          # as main.gd places the converter's glb
	get_root().add_child(root)
	var p3 := Lighthouse.settings(SceneLight.light_scene("CL3"))
	var f := Lighthouse.find_lantern(root, str(p3.material), p3.window)
	_expect(f[0], "CL3: lantern not found")
	if f[0]:
		var mi: MeshInstance3D = f[2]
		var box := Lighthouse.world_xf(mi) * mi.get_aabb()
		var pos: Vector3 = f[1]
		var rel := (pos.y - box.position.y) / box.size.y
		_expect(box.grow(0.01).has_point(pos), "CL3: lantern %s outside the prop's box %s" % [pos, box])
		_expect(rel > 0.8 and rel < 0.99, "CL3: lantern at %.2f of the prop's height" % rel)
		var c := box.get_center()
		_expect(Vector2(pos.x - c.x, pos.z - c.z).length() < 6.0, "CL3: lantern %.1f m off the prop's axis" % Vector2(pos.x - c.x, pos.z - c.z).length())
		print("CL3 lantern %s, %.1f m above the prop's base (prop %s, height %.1f m)" % [pos, pos.y - box.position.y, mi.name, box.size.y])
		# 4
		var lh := Lighthouse.new(); get_root().add_child(lh); lh.setup(p3, pos)
		_expect(lh.spots.size() == 2 and lh.beam != null and lh.flash_quad != null, "CL3: beams / spots / flash missing")
		lh.set_enabled(false)
		# the beam and flash are children of the hidden node (hidden with it); the spots are hidden themselves too
		var hidden := not lh.visible and lh.beam.get_parent() == lh and lh.flash_quad.get_parent() == lh
		for s in lh.spots: hidden = hidden and not s.visible and s.get_parent() == lh
		_expect(hidden, "CL3: set_enabled(false) leaves something visible")
		lh.set_enabled(true)
		_expect(lh.visible and lh.spots[0].visible and lh.spots[1].visible, "CL3: set_enabled(true) does not show it")
		lh.fixed_angle = 90.0; lh.update(0.0, 0.0)
		var ax := lh.beam.basis * Vector3.RIGHT
		_expect(ax.distance_to(Lighthouse.heading_dir(PI / 2.0)) < 1e-4, "CL3: beam axis %s at 90 deg" % ax)
		lh.free()
	root.free()
	print("%s lighthouse: %d checks, %d failed" % ["PASS" if failed == 0 else "FAIL", checks, failed])
	quit(1 if failed > 0 else 0)
