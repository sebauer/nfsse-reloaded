class_name ShiftKeys
extends RefCounted
## The game's shift key rule in the input layer: turns the shift key LEVEL a tick's input code reads into the EVENT the
## car gets (CarModel._tick's shift: 0 none, 1 down, 2 up). The car shifts on an event; this class decides when one comes.
##
## Game (0x48714, called by the input code 0x48990 before the pedals; toolkit/docs/EXE.md "Start and shift keys"): the key
## state of the last call is kept in car +0x3d5; a key level that differs from it and is not 0 is a new press, and +0x3d5
## takes the level. While the race clock [0x65c94] is under 300 (0x4872b, the start countdown, RaceStart.counting) only
## +0x3d5 follows the key: no press reaches the gearbox, and a key held through the countdown is no new press at 300.
## This is the one place of that countdown gate. Used by PlayerInput (the human player, with its latch in front) and by
## every check that feeds key levels from an EXE scenario (verify/gearbox.gd, aids.gd, nitro.gd, accel.gd, race_start.gd,
## shift_latch.gd; verify/emu/start_lights.py compares it with 0x48714).
##
## What the tick's input code reads besides the key (tick(), from the car and the race before the tick; the port's
## behaviour before this class, kept): a crash tick runs no input code (CarModel._crash_tick: +0x3d5 stays; in the
## countdown it still takes the key, as the gate came first); the race's take-over (RaceEnd.takes_over, 0x10180), a
## non-human driver (CarModel.driver) and both shift bits (CarModel.nitro_combo: the control word reader clears them,
## 0x49453) read no key: +0x3d5 = 0. A car reset (CarModel.reset, the race init: race_tick 0) clears +0x3d5.

var held := 0                       # +0x3d5: the key level the last tick's input code read (0 none, 1 down, 2 up)

## The event of the coming tick of `car` for the key level `level` held (0 none, 1 down, 2 up); `re` = the race's
## RaceEnd with its RaceStart (take-over and countdown; null: neither).
func tick(level: int, car: CarModel, re: RaceEnd = null) -> int:
	if car.race_tick == 0: held = 0
	var counting := re != null and re.start != null and re.start.counting()
	var blank := car.driver or car.nitro_combo or (re != null and re.takes_over(car))
	return event(level, counting, car.crashed and car.track != null, blank)

## The rule itself (see the top): `counting` = the countdown, `crashed` = a crash tick (no input code), `blank` = the
## input code reads no key.
func event(level: int, counting := false, crashed := false, blank := false) -> int:
	if crashed:
		if counting: held = level
		return 0
	if blank: level = 0
	var e := level if level != held and not counting else 0
	held = level
	return e

## Reloaded (PlayerInput's latch): a press between two ticks that the level cannot show reaches the car in this tick as
## `key`; +0x3d5 takes the level held now (the held key is no new press afterwards). Same reading as tick().
func press(key: int, level: int, car: CarModel, re: RaceEnd = null) -> int:
	if car.race_tick == 0: held = 0
	if car.crashed and car.track != null: return 0
	if car.driver or car.nitro_combo or (re != null and re.takes_over(car)):
		held = 0; return 0
	held = level
	return key
