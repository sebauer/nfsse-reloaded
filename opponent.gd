## One AI opponent in main.gd (`--opponent=<CAR>`): its own CarModel driven by an AiDriver (ai_driver.gd), drawn with
## the car's 3D model (wheels, steering, suspension and brake lights through CarMesh.update). No headlights, sound or
## skid marks; car-to-car collisions with the player (car_collision.gd; main.gd ticks both cars in lockstep). With the
## race simulation on it waits for the start (race clock 310, as the game's opponents, 0x7d0a7: just past the green
## light at 300).
## Rubber band (AiDriver.rubber, `rubber`; race setup checkbox, `--norubber`): needs the player's car (`player`), whose
## place, speed and crash / finish state go to the driver every frame.
class_name Opponent
extends Node3D

const START_CLOCK := 310           # the game's opponents start at race clock 310 (0x7d0a7)
const GRID_GAP := 3.5              # m beside the player's grid place

var car := CarModel.new()
var ai := AiDriver.new()
var mesh: CarMesh                  # null: no exported model, a plain box
var road: TrackRoad
var race_start: RaceStart
var strength := 0.85               # AiDriver.strength: share of the car's measured limits used (--strength=, race setup)
var car_id := ""                   # the car's file name in cars/ (as --opponent=), for the race setup
var rubber := true                 # rubber band (AiDriver.rubber) when there is a player; race setup, --norubber
var player: CarModel               # the player's car (main.gd); null = no rubber band

## Loads the car (PBS JSON). Returns "" or a note for the status line.
func load_car(pbs: Dictionary) -> String:
	car.load_pbs(pbs)
	for c in get_children(): remove_child(c); c.queue_free()
	mesh = CarMesh.create(car.car_name)
	if mesh != null:
		mesh._set_probe(false)           # no second "Reflect scenery" probe (the sky reflection stays)
		add_child(mesh)
		return ""
	var box := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(1.9, 1.2, 4.4)
	box.mesh = bm; box.position.y = 0.6; add_child(box)
	return "Opponent %s: no 3D model, box placeholder" % car.car_name

## Puts `c` on the grid beside the player's start place (CarModel.reset: START_NODE, half the right verge, 3 m
## ahead): GRID_GAP m to the left if the road has room there, else to the right.
static func grid(c: CarModel, r: TrackRoad) -> void:
	c.reset()                            # the player's place
	var n := r.node(c.segment)
	var lat := r.lateral(c.segment, c.pos)
	var side := -1.0 if r.verge_l[n] + lat >= GRID_GAP + 1.0 else 1.0
	var h := r.heading[n]
	c.pos += Vector2(-cos(h), sin(h)) * GRID_GAP * side
	c.place_on_road()
	c.prev_pos = c.pos; c.prev_heading = c.heading; c.prev_height = c.height
	c.prev_pitch = c.pitch; c.prev_roll = c.roll

## A new road (null = the test ground: the opponent is hidden and stands).
func set_road(r: TrackRoad) -> void:
	road = r
	visible = r != null
	if r == null: return
	car.set_track(r)
	ai.rubber = rubber and player != null
	if not ai.rubber: car.power_scale = 1.0
	ai.setup(car, r, strength)
	restart()

## Back to the grid (main.gd _reset, the race start).
func restart() -> void:
	if road == null: return
	var knocked := road.knocked.duplicate()
	grid(car, road)
	road.knocked = knocked               # the player's reset already cleared them; nothing else to keep
	ai.start_here()
	if mesh != null: mesh.reset_suspension()

## Per drawn frame: the driver's ticks, then the body like the player's (main.gd _process). main.gd instead calls
## prepare(), ticks ai.tick() in lockstep with the player's ticks (car-to-car collisions) and then place().
func frame(dt: float, cam: Camera3D) -> void:
	if road == null: return
	prepare()
	ai.step(dt)
	place(dt, cam)

## Once per drawn frame before the ticks: the start hold and the rubber band's view of the player.
func prepare() -> void:
	ai.hold = race_start != null and race_start.enabled and race_start.clock < START_CLOCK
	if ai.rubber:
		# the player's car for the performance comparison (calibrated once per car; again after a car change)
		if ai.player_car != str(player.pbs.get("_name", "car")): ai.set_player_car(player.pbs)
		ai.set_player(ai.node_f(player), player.v_long, player.crashed or RaceEnd.status(road, player.segment) == 2)

## Once per drawn frame after the ticks: the drawn body.
func place(dt: float, cam: Camera3D) -> void:
	if road == null: return
	var rp := car.render_pos(); var rh := car.render_heading()
	position = Vector3(rp.x, car.render_height(), rp.y)
	basis = car.render_basis(rh)
	if mesh != null: mesh.update(car, dt, cam)

## The sun of the coat's glint changed (SceneLight.coat_sun_changed).
func apply_sky() -> void:
	if mesh != null: mesh.apply_sky()
