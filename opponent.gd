## One AI opponent in main.gd (`--opponent=<CAR>`): its own CarModel driven by an AiDriver (ai_driver.gd), drawn with
## the car's 3D model (wheels, steering, suspension and brake lights through CarMesh.update) and its skid marks (main.gd's
## SkidMarks, the player's condition and look; kept on a player-only reset). Car lights as the player's
## (`lights`, car_lights.gd: beams, tail / brake glow, lens glow, red road light; the same "Headlights" settings, its own
## Auto tunnel switch from its own segment; beam shadows only near the camera, CarLights.shadow_lod; main.gd
## _car_lights calls step_lights). Engine, wind, tyre, crash and horn sounds in 3D (car_sound.gd, `sound`, after load_sound); car-to-car collisions with the player (car_collision.gd; main.gd ticks both cars in lockstep). With the
## race simulation on it waits for the start (race clock 310, as the game's opponents, 0x7d0a7: just past the green
## light at 300).
## Rubber band (AiDriver.rubber, `rubber`; race setup checkbox, `--norubber`): needs the player's car (`player`), whose
## place, speed and crash / finish state go to the driver every frame.
## Racecraft (ai_racecraft.gd, AiDriver.rc): the player's car is the other car the driver avoids, passes, follows,
## honks at and (`defend`; race setup checkbox, `--nodefend`) defends against; main.gd plays the horn.
class_name Opponent
extends Node3D

const START_CLOCK := 310           # the game's opponents start at race clock 310 (0x7d0a7)

var car := CarModel.new()
var ai := AiDriver.new()
var mesh: CarMesh                  # null: no exported model, a plain box
var lights: CarLights              # its car lights (rebuilt with the car; setup(null) for the box)
var road: TrackRoad
var race_start: RaceStart
var strength := AiDriver.STRENGTH_DEFAULT   # AiDriver.strength: share of the car's measured limits used (--strength=, race setup)
var car_id := ""                   # the car's file name in cars/ (as --opponent=), for the race setup
var rubber := true                 # rubber band (AiDriver.rubber) when there is a player; race setup, --norubber
var player: CarModel               # the player's car (main.gd); null = no rubber band
var race_cars: Array = []          # CarModel: every car of the race, this one included (main.gd, per frame)
var humans: Array = []             # CarModel: the human drivers' cars (the horn reacts to these only)
var defend := AiRacecraft.DEFEND_DEFAULT   # racecraft: defend the inside before corners (race setup, --nodefend)
var skids: SkidMarks               # main.gd's skid marks (shared by every car); null: none
var skid_key := "opp%d" % get_instance_id()   # this car's live strips in `skids` (never the player's key)
var sound: CarSound                # engine, wind, tyres, crashes and horn in 3D (load_sound); null = none

signal restarted                   ## after restart(): back on the grid (main.gd's drive log records the start state)

## Loads the car (PBS JSON). Returns "" or a note for the status line.
func load_car(pbs: Dictionary) -> String:
	car.load_pbs(pbs)
	if skids != null: skids.end(skid_key)
	for c in get_children():
		if c != sound: remove_child(c); c.queue_free()
	mesh = CarMesh.create(car.car_name)
	lights = CarLights.new(); lights.name = "lights"
	if mesh != null:
		mesh._set_probe(false)           # no second "Reflect scenery" probe (the sky reflection stays)
		add_child(mesh)
		add_child(lights); lights.setup(mesh, true, false)   # beams, no lamp-facing prop copies (the player's only)
		return ""
	add_child(lights); lights.setup(null)
	var box := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(1.9, 1.2, 4.4)
	box.mesh = bm; box.position.y = 0.6; add_child(box)
	return "Opponent %s: no 3D model, box placeholder" % car.car_name

## Loads the engine, wind, tyre, crash and horn sounds of the car (car_sound.gd as an opponent; after load_car). Returns ""
## or why they stay silent (no sound export, no bank for the car).
func load_sound() -> String:
	if sound == null:
		sound = CarSound.new(false); sound.name = "sound"; add_child(sound)
	sound.car = car
	return sound.load_car(car.car_name)

## One sound pass after the opponent's physics tick (main.gd lockstep); the horn while the racecraft honks
## (ai_racecraft.gd decides, the game's 0x80974 plays it per tick).
func sound_tick() -> void:
	if sound == null or road == null: return
	sound.horn = ai.rc.honking
	sound.tick()

## Puts `c` on the opponent's grid place (Head To Head slot 6, the racer placement 0x7c7e8 / 0x7c294; toolkit
## docs/EXE.md "Start grid"): node 20 beside the player (CarModel.reset, slot 7), lateral TrackRoad.grid_lateral
## (AL / CL the left lane, CY the inner lane, TR3 the outer left lane, circuits w / 2 left of the node line), heading
## along the road, plus `ahead` m in world z as the EXE's random 0 ... 1 m (`ahead` < 0: random; the checks fix it).
## The driver record's lane offset (+0x33c) is 0 for Head To Head (record H) and not applied.
static func grid(c: CarModel, r: TrackRoad, ahead := -1.0) -> void:
	c.reset()                            # state as at the race start (and the player's place)
	var n := CarModel.START_NODE
	var s := r.start(n, r.grid_lateral(TrackRoad.GRID_OPPONENT_SLOT, n))
	c.heading = s.heading; c.segment = s.segment
	c.pos = s.pos + Vector2(0.0, ahead if ahead >= 0.0 else randf())
	c.place_on_road()
	c.prev_pos = c.pos; c.prev_heading = c.heading; c.prev_height = c.height; c.prev_road_height = c.road_height
	c.prev_pitch = c.pitch; c.prev_roll = c.roll

## A new road (null = the test ground: the opponent is hidden and stands).
func set_road(r: TrackRoad) -> void:
	road = r
	visible = r != null
	if r == null:
		if sound != null: sound.silence()
		return
	car.set_track(r)
	ai.rubber = rubber and player != null
	if not ai.rubber: car.power_scale = 1.0
	ai.setup(car, r, strength)
	restart()

## Back to the grid (main.gd _reset, the race start). `ahead`: grid()'s random 0 ... 1 m (< 0: random; the drive log's
## replay, verify/replay_log.gd, gives the logged one).
func restart(ahead := -1.0) -> void:
	if road == null: return
	var knocked := road.knocked.duplicate()
	grid(car, road, ahead)
	road.knocked = knocked               # the player's reset already cleared them; nothing else to keep
	ai.start_here()
	if mesh != null: mesh.reset_suspension()
	if skids != null: skids.end(skid_key)   # the marks stay (a new road clears them all, main.gd)
	if lights != null: lights.auto_reset()   # headlights Auto: from the grid node at once
	if sound != null: sound.reset()
	restarted.emit()

## Per drawn frame main.gd calls prepare(), ticks ai.tick() in lockstep with the player's ticks (car-to-car
## collisions, main.gd _simulate) and then place() (main.gd _process).
## Once per drawn frame before the ticks: the start hold and the rubber band's view of the player.
func prepare() -> void:
	ai.hold = race_start != null and race_start.enabled and race_start.clock < START_CLOCK
	# racecraft (ai_racecraft.gd): every other car of the race (main.gd `race_cars`: the player, other opponents, later
	# traffic and police) is avoided, passed, followed, defended against; the horn reacts to the humans only
	var others: Array = []
	for c in race_cars:
		if c != null and c != car: others.append(c)
	ai.rc.others = others; ai.rc.players = humans; ai.rc.defend = defend
	if ai.rubber:
		# the player's car for the performance comparison (calibrated once per car; again after a car change)
		if ai.player_car != str(player.pbs.get("_name", "car")): ai.set_player_car(player.pbs)
		ai.set_player(ai.node_f(player), player.v_long, player.crashed or RaceEnd.status(road, player.segment) == 2)

## Once per drawn frame after the ticks: the drawn body and its skid marks.
func place(dt: float) -> void:
	if road == null: return
	var rp := car.render_pos(); var rh := car.render_heading()
	position = Vector3(rp.x, car.render_height(), rp.y)
	basis = car.render_basis(rh)
	if mesh != null: mesh.update(car, dt)
	if skids != null: skids.draw(skid_key, transform, mesh, car.skid_f, car.skid_r)

func _exit_tree() -> void:
	if skids != null: skids.end(skid_key)   # removed (race setup): its live strips go, its marks stay

## Its car lights, once per drawn frame after place() (main.gd _car_lights): Auto's tunnel switch from its own segment
## and physics ticks, the target as the player's (`dark`: the scene's "dark" flag on a track), `scene_head` = the
## scene's headlight factor (SceneLight.apply sets the player's), beam shadows by the distance to `view` (the camera).
func step_lights(dt: float, dark: bool, scene_head: float, view: Vector3) -> void:
	if lights == null or mesh == null or road == null: return
	lights.scene_head = scene_head
	var auto := lights.auto_update(road, car.segment, car.timer_ticks)
	lights.step(dt, CarLights.target(dark, auto))
	lights.shadow_lod(view)

## The sun of the coat's glint changed (SceneLight.coat_sun_changed).
func apply_sky() -> void:
	if mesh != null: mesh.apply_sky()
