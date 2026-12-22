## The race's standings: laps, race order, finish times and lap times of every racer (the player and the AI opponents).
## Reloaded's own bookkeeping after the game's rules (toolkit docs/EXE.md "Race positions and results", static reading):
## - Lap counter (car +0x50, segment update 0x5056c): starts at 1; on a circuit the lap goes up when the segment wraps
##   from the last one (> nodes - 2) to below 2 (the line is node 0: the grid, nodes 18 ... 32, lies past it, so the
##   first lap is that much shorter), and down again on the way back (the game; Reloaded deviates, below). The race
##   time of the crossing is the lap's split (records 0x6ea80 + 0x1d2 × car, + 4 × lap; clock - 300).
## - Race status (0x5162c / 0x516d4): circuits 1 below lap 1, 2 (finished) above the total laps [0x5c160] (race setup,
##   default 4 in the game, 2 here); open roads by the finish segment (race_end.gd). A car's finish time (record + 0x1bc)
##   is the race time of the first tick with status 2 (0x51760).
## - Order (list sort 0x518c0, position loop 0x2e40e): every car sorted by its progress +0x4c = (lap - 1) × nodes +
##   segment (open roads: the segment), ties by the distance past its node (+0x39d); place = cars - index. The player's
##   place once finished (0x2e396): 1 + the racers with a finish time below his own.
## Reloaded deviation (owner 2026-12-11): a lap that has begun runs through. The game takes a lap off when a car drives
## back over the line and counts it again (and restarts the lap time) when it crosses forwards again; Reloaded keeps a
## signed count of the crossings (`cross`, for the race order's progress only) and shows, times and finishes by the
## highest lap reached (`lap`, a high-water mark): only a crossing to a lap number above every one before records a lap
## time and starts the next one; a reverse and the crossing back change neither. So the circuits' status 1 (lap below 1)
## never occurs.
## Reloaded's rule for the order (the game's, written as one sort): finished cars first, by finish time; then the running cars by
## progress = (lap - 1) × nodes + the fractional node (TrackRoad.along_f: segment + share of the way to the next node);
## equal values keep the last order (the EXE's bubble sort swaps only on "greater"). Updated once per physics tick after
## every car's tick and the collisions (main.gd lockstep, verify scripts), the race time from the race clock.
## Time trial: the game shows 1/2 or 2/2 against the track record's split ([0x6ea6c]); Reloaded has no records: 1/1.
class_name RaceOrder
extends RefCounted

const LAPS_DEFAULT := 2            # circuits: laps of a race (Reloaded's default; the game's race setup default is 4)
const LAPS_MAX := 16
const LAPS_OPTIONS := [1, 2, 3, 4, 5, 6, 8, 10, 12, 16]   # race setup popup
## Display names of the game's cars (results table); other ids are shown as they are.
const CAR_NAMES := {"TSUPRA": "Toyota Supra", "LDIABL": "Lamborghini Diablo", "P911": "Porsche 911",
	"CZR1": "Corvette ZR-1", "F512TR": "Ferrari 512TR", "DVIPER": "Dodge Viper", "ANSX": "Acura NSX",
	"MRX7": "Mazda RX-7", "WARRIOR": "Warrior"}

class Racer:
	var car: CarModel
	var id := ""                   # car id (its PBS name)
	var slot := 0                  # car k of the race (0 = the player)
	var ai: AiDriver = null        # the opponent's driver (null: the player)
	var lap := 1                   # car +0x50 as a high-water mark: the highest lap reached (display, times, finish)
	var cross := 0                 # signed line crossings since the start (forwards + 1, backwards - 1): the progress
	var prev_seg := -1
	var splits := PackedFloat64Array()   # race time at the end of lap 1, 2 ... (circuits)
	var finish := -1.0             # race time of the finish (-1: running)
	var progress := 0.0            # cross × nodes + fractional node (continuous over a reverse across the line)
	var place := 0                 # 1 ... N
	var first_valid := true        # lap 1 began on the grid (else no lap time for it: --seg starts mid-lap)
	func finished() -> bool: return finish >= 0.0
	## Lap time of lap k (1 ...), -1 if not done or not valid.
	func lap_time(k: int) -> float:
		if k < 1 or k > splits.size(): return -1.0
		if k == 1: return splits[0] if first_valid else -1.0
		return splits[k - 1] - splits[k - 2]
	## Best completed lap, -1 if none.
	func best_lap() -> float:
		var b := -1.0
		for k in range(1, splits.size() + 1):
			var t := lap_time(k)
			if t >= 0.0 and (b < 0.0 or t < b): b = t
		return b
	## Race time at the start of the current lap.
	func lap_start() -> float:
		var k := mini(lap - 1, splits.size())
		return splits[k - 1] if k >= 1 else 0.0

var laps := LAPS_DEFAULT           # circuits: total laps ([0x5c160]); open roads: not used
var road: TrackRoad = null
var racers: Array[Racer] = []      # by slot (0 = the player)
var order: Array[Racer] = []       # race order, place 1 first
var time := 0.0                    # race time of the last update (s)
var _by_car := {}                  # CarModel -> Racer

## A new race: `cars` = [the player's car, the opponents' cars ...] (slot = index), `ais` the drivers (null for the
## player), on road `r`. Every lap counter 1, no times.
func setup(r: TrackRoad, cars: Array, ais: Array = []) -> void:
	for e in racers:
		if e.ai != null and e.ai.race == self: e.ai.race = null      # no reference cycle left behind
	road = r; racers.clear(); _by_car.clear()
	for k in cars.size():
		var e := Racer.new(); e.car = cars[k]; e.slot = k
		e.id = str((cars[k] as CarModel).pbs.get("_name", (cars[k] as CarModel).car_name))
		e.ai = ais[k] if k < ais.size() else null
		if e.ai != null: e.ai.race = self
		racers.append(e); _by_car[e.car] = e
	reset()

## Back to the start of the race (every racer on its grid place).
func reset() -> void:
	time = 0.0
	for e in racers:
		e.lap = 1; e.cross = 0; e.splits = PackedFloat64Array(); e.finish = -1.0; e.prev_seg = e.car.segment
		e.first_valid = road == null or not road.closed or e.car.segment <= 40     # the grid: nodes 18 ... 32
		if e.ai != null: e.ai.race_done = false
		e.progress = _progress(e)
	_sort()

## Only the player's car back to its grid place (main.gd _reset(true): left the road while opponents race): its lap
## counter starts again (a car past the line stays finished).
func reset_car(c: CarModel) -> void:
	var e: Racer = _by_car.get(c)
	if e == null: return
	e.prev_seg = c.segment
	if not e.finished(): e.lap = 1; e.cross = 0; e.splits = PackedFloat64Array(); e.first_valid = true

## Car `c` put somewhere mid-lap (main.gd --seg): its lap counter from there, no time for that first lap.
func start_mid(c: CarModel) -> void:
	var e: Racer = _by_car.get(c)
	if e == null: return
	e.prev_seg = c.segment; e.first_valid = false; e.progress = _progress(e)

## Once per physics tick after every car's tick (and the collisions); `t` = race time now (s).
func update(t: float) -> void:
	time = t
	if road == null: return
	var n := road.count
	for e in racers:
		var s := e.car.segment
		if road.closed and e.prev_seg >= 0:
			if e.prev_seg > n - 2 and s < 2:                   # over the line forwards (0x505a6)
				e.cross += 1
				if e.cross + 1 > e.lap:                        # a lap never reached before: its split, the next lap
					if e.splits.size() < e.lap: e.splits.resize(e.lap)
					e.splits[e.lap - 1] = t
					e.lap = e.cross + 1
			elif e.prev_seg < 2 and s > n - 2:                 # back over it (the game 0x5069f: lap - 1; Reloaded: the
				e.cross -= 1                                   # lap runs through, only the progress goes back)
		e.prev_seg = s
		if not e.finished() and status(e) == 2:
			e.finish = t
			if e.ai != null and road.closed: e.ai.race_done = true
		e.progress = _progress(e)
	_sort()

## Race status of a racer as 0x5162c: 0 racing, 1 before the start (open road: below segment 12; circuit: lap 0,
## never with the high-water lap), 2 finished (circuits: the highest lap reached above the laps).
func status(e: Racer) -> int:
	if road == null: return 0
	if road.closed:
		if laps <= 0: return 0
		if e.lap < 1: return 1
		return 2 if e.lap > laps else 0
	return RaceEnd.status(road, e.car.segment)

func _progress(e: Racer) -> float:
	if road == null: return 0.0
	var f := road.along_f(e.car.segment, e.car.pos)
	return float(e.cross) * road.count + f if road.closed else f

func _sort() -> void:
	var prev := order.duplicate()
	if prev.size() != racers.size(): prev = racers.duplicate()
	var rank := {}
	for i in prev.size(): rank[prev[i]] = i
	order = racers.duplicate()
	order.sort_custom(func(a: Racer, b: Racer) -> bool:
		if a.finished() != b.finished(): return a.finished()
		if a.finished():
			if a.finish != b.finish: return a.finish < b.finish
		elif a.progress != b.progress: return a.progress > b.progress
		return int(rank.get(a, a.slot)) < int(rank.get(b, b.slot)))
	for i in order.size(): order[i].place = i + 1

func racer(c: CarModel) -> Racer:
	return _by_car.get(c)

## Place 1 ... N of car `c` (1 for a car not in the race).
func place(c: CarModel) -> int:
	var e: Racer = _by_car.get(c)
	return e.place if e != null else 1

func finished(c: CarModel) -> bool:
	var e: Racer = _by_car.get(c)
	return e != null and e.finished()

## Lap counter of car `c` (1 for a car not in the race).
func lap_of(c: CarModel) -> int:
	var e: Racer = _by_car.get(c)
	return e.lap if e != null else 1

## Circuits: car `c` is on its last lap and has not finished.
func on_last_lap(c: CarModel) -> bool:
	var e: Racer = _by_car.get(c)
	return e != null and road != null and road.closed and laps > 0 and e.lap >= laps and not e.finished()

## Display name of a car id (CAR_NAMES, "_tuned" ignored).
static func car_title(id: String) -> String:
	return CAR_NAMES.get(id.trim_suffix("_tuned").to_upper(), id)

## Gap to the winner: +s.cc below a minute, else +m:ss.cc.
static func gap_text(t: float) -> String:
	if t < 0.0: return "-"
	return "+%.2f" % t if t < 60.0 else "+" + time_text(t)

## m:ss.cc (results table).
static func time_text(t: float) -> String:
	if t < 0.0: return "-"
	var c := roundi(t * 100.0)
	@warning_ignore("integer_division")
	return "%d:%02d.%02d" % [c / 6000, (c / 100) % 60, c % 100]
