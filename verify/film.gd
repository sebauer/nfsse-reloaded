extends SceneTree
## Films a drive that is the same every time: the car is moved along the road at a fixed step per frame (the render cost
## probe's drive, src/debug/perf_probe.gd: no physics, no steering) and every drawn frame is written as a picture, for
## verify/flashes.py (flashes and pops) or for a video. Unlike --write-movie it films at any window size. Needs a renderer:
##
##   Godot --path . --fixed-fps 60 --resolution 3840x1080 -s res://verify/film.gd -- --track=CL1 --reimagined --seg=300 --speed=150 \
##         --nopanel --nodebug --nodebugmap --nohud --perf=base --perfsize=3840x1080 --perfframes=900 --film=<folder>
##   --film=<folder>       the pictures: f00000.jpg ... (made if missing), and nodes.txt: the road node of every frame
##   --filmhide=a,b,...    hides suspects: names of materials (rb_glass ...) or the starts of node names of the Reimagined world
##   --filmfull            everything in its full version at any distance (the reference for flashes.py --truth; slow)
##   --filmset=k=v,...     sets a shader parameter on every material of the Reimagined world, e.g. --filmset=gust=0
##
## Then: ffmpeg -framerate 60 -i <folder>/f%05d.jpg -c:v libx264 -crf 18 -pix_fmt yuv420p clip.mp4
const WARM := 122                      # the probe's own warm-up and settling frames: the car only starts to move then
var main: Node
var out := ""
var hide := PackedStringArray()
var sets := PackedStringArray()
var f := 0
var nodes: FileAccess

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--film="): out = a.substr(7)
		if a.begins_with("--filmhide="): hide = a.substr(11).split(",", false)
		if a.begins_with("--filmset="): sets = a.substr(10).split(",", false)
	DirAccess.make_dir_recursive_absolute(out); nodes = FileAccess.open(out + "/nodes.txt", FileAccess.WRITE)
	main = (load(ProjectSettings.get_setting("application/run/main_scene")) as PackedScene).instantiate(); root.add_child(main)

func _process(_d: float) -> bool:
	f += 1
	if f == 30: _switch()
	if f > WARM:
		root.get_texture().get_image().save_jpg("%s/f%05d.jpg" % [out, f - WARM - 1], 0.9)
		nodes.store_line(str(main.car.segment)); nodes.flush()
	return false                       # (the probe ends the run)

func _switch() -> void:
	var w: ReimaginedWorld = main.reimagined
	if w == null or w.root == null: return
	for h in hide:
		if h.begins_with("rb_"):
			var s := Shader.new(); s.code = "shader_type spatial;\nvoid fragment() { discard; }"; w.material(h).shader = s
		else:
			for n in w.root.find_children(h + "*", "GeometryInstance3D", true, false): (n as Node3D).visible = false
			for n in w.root.find_children("*_" + h + "*", "GeometryInstance3D", true, false): (n as Node3D).visible = false
	if "--filmfull" in OS.get_cmdline_user_args():
		w.no_distance()
	for s in sets:
		var kv := s.split("=")
		for m: ShaderMaterial in w._mats.values(): m.set_shader_parameter(kv[0], float(kv[1]))
