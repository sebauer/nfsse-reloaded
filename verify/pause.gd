extends SceneTree
# The game's pause (main.gd set_paused, key P / pad Start) during a race on AL1 against one opponent, headless (no mixer:
# the voices' pause flags, nothing heard). Frame rate capped at 60 (Engine.max_fps), so the paused frames take real time.
# 1. Once the countdown is over (race clock past RaceStart.GO), the pause action pressed: for PAUSE_FRAMES drawn frames
#    the race clock, the player's and the opponent's race_tick, the player's tick accumulator (car._acc) and the drive
#    log's frame stand, no car tick at all; every voice of both cars is held (CarSound.is_paused), the SFX bus muted
#    (SoundBuses.paused), the particles stand (speed_scale 0) and the pause box is shown.
# 2. The pause action again: the resume. No catch-up: the first RESUME_FIRST frames tick at most RESUME_FIRST_MAX times
#    (the frame time's share, not the paused seconds), over RESUME_FRAMES frames the ticks follow the frame time
#    (sum dt × 30 within RESUME_TOL), the opponent ticks with the player (lockstep) and the clock advances 2 per tick;
#    voices, bus and particles run again, the box is gone.
# 3. The pause is refused while the results table is open.
#   Godot --headless --path . -s res://verify/pause.gd -- --track=AL1 --opponent=DVIPER --race
const PAUSE_FRAMES := 120
const RESUME_FIRST := 5
const RESUME_FIRST_MAX := 4
const RESUME_FRAMES := 60
const RESUME_TOL := 3.0
var main: Node
var f := 0
var phase := 0             # 0 = waiting for the race to run, 1 = paused, 2 = resumed, 3 = done
var n := 0                 # frames in the phase
var ok := true
var ticks := 0             # player ticks (CarModel.ticked)
var at := {}               # the state at the pause
var resume_ticks := 0
var resume_dt := 0.0
var resume_opp := 0
var resume_clock := 0
var first_ticks := 0
var wait := -1             # frames since the key was pressed, -1 = taken
var release := -1          # frames until the key is let go again

func _initialize() -> void:
	Engine.max_fps = 60
	var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
	main = sc.instantiate()
	root.add_child(main)

func _process(d: float) -> bool:
	f += 1
	if f == 2: (main.get("car") as CarModel).ticked.connect(func() -> void: ticks += 1)
	if f < 3: return false
	if f > 3000:
		print("pause: race never ran (clock %d)" % (main.get("race_start") as RaceStart).clock)
		return _end(false)
	var car: CarModel = main.get("car")
	var rs: RaceStart = main.get("race_start")
	var ops: Array = main.get("opponents")
	if ops.is_empty() or not main.get("race_on"):
		print("pause: SKIP (needs --track=AL1 --opponent=DVIPER --race)")
		return _end(false)
	var oc: CarModel = (ops[0] as Opponent).car
	if release >= 0:
		release -= 1
		if release == 0:
			var up := InputEventAction.new(); up.action = &"pause"; up.pressed = false
			Input.parse_input_event(up)
	if wait >= 0:                  # the key pressed: until main.gd has taken it (the event reaches it next frame)
		wait += 1
		if main.get("paused") != (phase == 1):
			if wait > 5:
				print("pause: the pause key was not taken (phase %d)" % phase); return _end(false)
			return false
		wait = -1; n = 0
	n += 1
	match phase:
		0:
			if rs.clock <= RaceStart.GO + 60 or (main.get("loading") as Loading).active: return false
			_press()
			phase = 1
		1:
			if n == 1:
				at = {"clock": rs.clock, "tick": car.race_tick, "opp": oc.race_tick, "acc": car._acc, "ticks": ticks,
					"frame": main.get("drivelog_frame")}
				var held := _held(ops, true)
				print("paused: clock %d, player tick %d, opponent tick %d; voices held %s, SFX muted %s, particles stand %s, box %s" % [
					rs.clock, car.race_tick, oc.race_tick, held[0], held[1], held[2], held[3]])
				ok = ok and main.get("paused") and held[0] and held[1] and held[2] and held[3]
			var still: bool = rs.clock == at.clock and car.race_tick == at.tick and oc.race_tick == at.opp \
				and car._acc == at.acc and ticks == at.ticks and main.get("drivelog_frame") == at.frame
			if not still:
				print("paused frame %d: moved (clock %d, player tick %d, opponent tick %d, acc %.4f, ticks %d)" % [n, rs.clock,
					car.race_tick, oc.race_tick, car._acc, ticks - at.ticks])
				ok = false
			if n == PAUSE_FRAMES:
				print("%d paused frames: clock %d, player tick %d, opponent tick %d (unchanged %s)" % [n, rs.clock,
					car.race_tick, oc.race_tick, still])
				_press()
				phase = 2
		2:
			if n == 1:
				resume_clock = rs.clock; resume_opp = oc.race_tick; resume_ticks = ticks
				var held := _held(ops, false)
				print("resumed: voices running %s, SFX open %s, particles running %s, box hidden %s" % [held[0], held[1], held[2], held[3]])
				ok = ok and not main.get("paused") and held[0] and held[1] and held[2] and held[3]
			if n >= 2: resume_dt += d      # the frame time of the frames whose ticks are counted below
			if n == RESUME_FIRST + 1:
				first_ticks = ticks - resume_ticks
			if n == RESUME_FRAMES + 1:
				var t := ticks - resume_ticks
				var want := resume_dt * CarModel.TICK
				var opp_t := oc.race_tick - resume_opp
				var clk := rs.clock - resume_clock
				var good: bool = first_ticks <= RESUME_FIRST_MAX and absf(t - want) <= RESUME_TOL and opp_t == t \
					and clk == t * RaceStart.CLOCK_PER_TICK
				print("resume: %d ticks in the first %d frames (max %d); %d ticks in %d frames for %.3f s (expected %.1f ± %.0f); opponent %d, clock +%d: %s" % [
					first_ticks, RESUME_FIRST, RESUME_FIRST_MAX, t, RESUME_FRAMES, resume_dt, want, RESUME_TOL, opp_t, clk,
					"ok" if good else "WRONG"])
				ok = ok and good
				# 3. refused over the results table
				var res: RaceResults = main.get("results")
				res.open()
				main.call("set_paused", true)
				var refused: bool = not main.get("paused")
				res.close()
				print("pause over the results table refused: %s" % refused)
				ok = ok and refused
				return _end(ok)
	return false

## The pause key as pressed by the player (the action, as P or pad Start give it): down this frame, up the next.
func _press() -> void:
	var e := InputEventAction.new(); e.action = &"pause"; e.pressed = true
	Input.parse_input_event(e)
	wait = 0; release = 3

## [voices, SFX bus, particles, box] all in the paused (`on`) or the running state.
func _held(ops: Array, on: bool) -> Array:
	var snd: CarSound = main.get("snd")
	var voices := snd.is_paused() == on
	for o: Opponent in ops: voices = voices and o.sound != null and o.sound.is_paused() == on
	var sfx := SoundBuses.paused == on and AudioServer.is_bus_mute(SoundBuses.bus(SoundBuses.SFX)) == on
	var parts := true
	var fx: CarParticles = main.get("fx")
	for e: GPUParticles3D in fx.find_children("*", "GPUParticles3D", true, false):
		parts = parts and (e.speed_scale == 0.0) == on
	var box := (main.get("pause_box") as Control).visible == on
	return [voices, sfx, parts, box]

func _end(good: bool) -> bool:
	print("pause: %s" % ("PASS" if good else "FAIL"))
	quit(0 if good else 1)
	return true
