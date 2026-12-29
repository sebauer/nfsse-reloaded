## An AI opponent in main.gd (`--opponent=<CAR>` one, `--field` / `--opponents=` / race setup "Single race" up to 7): its own CarModel driven by an AiDriver (ai_driver.gd), drawn with
## the car's 3D model (wheels, steering, suspension and brake lights through CarMesh.update) and its skid marks (main.gd's
## SkidMarks, the player's condition and look; kept on a player-only reset). Car lights as the player's
## (`lights`, car_lights.gd: beams, tail / brake glow, lens glow, red road light; the same "Headlights" settings, its own
## Auto tunnel switch from its own segment; beam shadows only near the camera, CarLights.beam_lod; main.gd
## _car_lights calls step_lights). Engine, wind, tyre, crash and horn sounds in 3D (car_sound.gd, `sound`, after load_sound); car-to-car collisions with the player (car_collision.gd; main.gd ticks both cars in lockstep). With the
## race simulation on it waits for the start (race clock 310, as the game's opponents, 0x7d0a7: just past the green
## light at 300).
## Rubber band (AiDriver.rubber, `rubber`; race setup checkbox, `--norubber`): needs the player's car (`player`), whose
## place, speed and crash / finish state go to the driver every frame.
## Racecraft (ai_tactics.gd, AiDriver.rc): the player's car is the other car the driver avoids, passes, follows,
## honks at (`defend`, race setup checkbox / `--nodefend`, is passed on but not used by the tactics yet); main.gd
## plays the horn. Several opponents (link_field): every other car of the race is in its racecraft, the other
## opponents' tactics are its peers (their published plans), and its decisions run on its own tick phase.
## Grid place: `slot` and `racers` (TrackRoad.grid_node / grid_lateral; Head To Head: slot 6 of 2 racers).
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
var car_id := ""                   # the car's file name in gamedata/cars/ (as --opponent=), for the race setup
var rubber := true                 # rubber band (AiDriver.rubber) when there is a player; race setup, --norubber
var player: CarModel               # the player's car (main.gd); null = no rubber band
var race_cars: Array = []          # CarModel: every car of the race, this one included (main.gd, per frame)
var humans: Array = []             # CarModel: the human drivers' cars (the horn reacts to these only)
var defend := AiTactics.DEFEND_DEFAULT   # racecraft: defend the inside before corners (race setup, --nodefend; not in the tactics yet)
var skids: SkidMarks               # main.gd's skid marks (shared by every car); null: none
var skid_key := "opp%d" % get_instance_id()   # this car's live strips in `skids` (never the player's key)
var fx: CarParticles               # main.gd's particle effects (shared by every car, key skid_key); null: none
var sound: CarSound                # engine, wind, tyres, crashes and horn in 3D (load_sound); null = none
var slot := TrackRoad.GRID_OPPONENT_SLOT   # grid slot (toolkit docs/EXE.md "Start grid"; FIELD_SLOTS for a single race)
var racers := 2                    # racers on the grid (> 2: the staggered grid)
var field: Array = []              # Opponent: every opponent of the race, this one included (link_field)
var traffic: Traffic = null        # the road traffic (main.gd); its cars near this one are in its racecraft (prepare)

## Grid slot of car k of a single race (0x370c0, type 2: car 0 = the player .. 7): slot 7, 6, 2, 3, 4, 5, 1, 0.
const FIELD_SLOTS := [7, 6, 2, 3, 4, 5, 1, 0]

signal restarted                   ## after restart(): back on the grid (main.gd's drive log records the start state)

## Loads the car (PBS JSON). Returns "" or a note for the status line.
func load_car(pbs: Dictionary) -> String:
	car.load_pbs(pbs)
	return load_body()

## The car's 3D model and its lights, also anew for the car as it is (main.gd _load_track: "New car models" switched).
func load_body() -> String:
	if skids != null: skids.end(skid_key)
	for c in get_children():
		if c != sound: remove_child(c); c.queue_free()
	mesh = CarMesh.create(car.car_name)
	lights = CarLights.new(); lights.name = "lights"
	if mesh != null:
		mesh.drop_probe()                # no "Reflect scenery" probe of its own
		add_child(mesh)
		add_child(lights); lights.setup(mesh, true, false)   # beams, no lamp-facing prop copies (the player's only)
		CarReflections.join(mesh, mesh)  # mirrored in the player's car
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
## (ai_tactics.gd decides, AiTactics.honking; the game's 0x80974 plays it per tick).
func sound_tick() -> void:
	if sound == null or road == null: return
	sound.horn = ai.rc.honking
	sound.tick()

## Puts `c` on the opponent's grid place (Head To Head slot 6, the racer placement 0x7c7e8 / 0x7c294; toolkit
## docs/EXE.md "Start grid"): node 20 beside the player (CarModel.reset, slot 7), lateral TrackRoad.grid_lateral
## (AL / CL the left lane, CY the inner lane, TR3 the outer left lane, circuits w / 2 left of the node line), heading
## along the road, plus `ahead` m in world z as the EXE's random 0 ... 1 m (`ahead` < 0: random; the checks fix it).
## The driver record's lane offset (+0x33c) is 0 for Head To Head (record H) and not applied.
## With more than 2 racers (`racers`, a single race): slot `slot`, node 32 - 2 x slot (put).
static func grid(c: CarModel, r: TrackRoad, ahead := -1.0, slot_ := TrackRoad.GRID_OPPONENT_SLOT, racers_ := 2) -> void:
	c.reset()                            # state as at the race start (and the player's place)
	put(c, r, slot_, racers_, ahead if ahead >= 0.0 else randf())

## Puts `c` (after its reset) on grid slot `slot_` of `racers_` (toolkit docs/EXE.md "Start grid"): node
## TrackRoad.grid_node, lateral TrackRoad.grid_lateral, heading along the road, `ahead` m further in world z (the
## racers' random 0 ... 1 m; the human 0: 0x7c938 has no random). main.gd puts the player of a single race here
## (slot 7, node 18; CarModel.reset has the Head To Head place, node 20).
static func put(c: CarModel, r: TrackRoad, slot_: int, racers_: int, ahead := 0.0) -> void:
	var n := TrackRoad.grid_node(slot_, racers_)
	var s := r.start(n, r.grid_lateral(slot_, n))
	c.heading = s.heading; c.segment = s.segment
	c.pos = s.pos + Vector2(0.0, ahead)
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
	grid(car, road, ahead, slot, racers)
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
	# racecraft (ai_tactics.gd): every other car of the race (main.gd `race_cars`: the player, other opponents, later
	# traffic and police) is avoided, passed, followed; the horn reacts to the humans only
	var others: Array = []
	for c in race_cars:
		if c != null and c != car: others.append(c)
	# road traffic (traffic.gd) near the car: hard cars in its racecraft (AiTactics.Kind.TRAFFIC); none: as before
	ai.traffic_on = traffic != null and traffic.active
	if traffic != null and traffic.active: traffic.ai_view(ai.rc, others, car.segment)
	else: ai.rc.others = others
	ai.rc.players = humans; ai.rc.defend = defend
	var peers := {}
	for o: Opponent in field:
		if o != self and o.road != null: peers[o.car] = o.ai.rc
	ai.rc.peers = peers
	if ai.rubber:
		# the player's car for the performance comparison (calibrated once per car; again after a car change)
		if ai.player_car != str(player.pbs.get("_name", "car")): ai.set_player_car(player.pbs)
		ai.set_player(ai.node_f(player), player.v_long, player.crashed or RaceEnd.status(road, player.segment) == 2
			or (road.closed and ai.race != null and ai.race.finished(player)))      # circuits: after his last lap

## The opponents `ops` of one race with the player's car `player_car`: every car in each one's racecraft, the others'
## tactics as its peers, decision phase k mod AiTactics.DECIDE_TICKS (main.gd per frame; the checks once).
static func link_field(ops: Array, player_car: CarModel) -> void:
	var cars: Array = [player_car] if player_car != null else []
	for o: Opponent in ops: cars.append(o.car)
	for k in ops.size():
		var o: Opponent = ops[k]
		o.race_cars = cars; o.humans = [player_car] if player_car != null else []; o.field = ops
		o.ai.rc.phase = k % AiTactics.DECIDE_TICKS

## Once per drawn frame after the ticks: the drawn body, its skid marks and particle effects.
func place(dt: float) -> void:
	if road == null: return
	var rp := car.render_pos(); var rh := car.render_heading()
	position = Vector3(rp.x, car.render_height(), rp.y)
	basis = car.render_basis(rh)
	if mesh != null: mesh.update(car, dt)
	if skids != null: skids.draw(skid_key, transform, mesh, car.skid_f, car.skid_r, car.slide_f, car.slide_r,
			car.segment)
	if fx != null: fx.draw(skid_key, transform, mesh, car, road)

func _exit_tree() -> void:
	if skids != null: skids.end(skid_key)   # removed (race setup): its live strips go, its marks stay
	if fx != null: fx.end(skid_key)         # its emitters go
	ai.rc.peers = {}                     # the tactics refer to each other through their peers: no cycle left behind
	ai.race = null                       # the race's standings refer to the driver
	field = []

## Its car lights, once per drawn frame after place() (main.gd _car_lights): Auto's tunnel switch from its own segment
## and physics ticks, the target as the player's (`dark`: the scene's "dark" flag on a track), `scene_head` = the
## scene's headlight factor (SceneLight.apply sets the player's), beam shadows and fog cones by the distance to `view`
## (the camera).
func step_lights(dt: float, dark: bool, scene_head: float, view: Vector3) -> void:
	if lights == null or mesh == null or road == null: return
	lights.scene_head = scene_head
	var auto := lights.auto_update(road, car.segment, car.timer_ticks)
	lights.step(dt, CarLights.target(dark, auto))
	lights.beam_lod(view)
	lights.beam_fog_lod(view)

## The sun of the coat's glint changed (SceneLight.coat_sun_changed).
func apply_sky() -> void:
	if mesh != null: mesh.apply_sky()
