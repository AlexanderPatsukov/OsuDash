class_name SimDriver
extends RefCounted
## Feeds a timestamped input list ([[time, is_press], ...]) into a PlayerSim.
## Events with time <= the tick being computed are applied before stepping.

var sim: PlayerSim
var ins: Array
var k := 0


func _init(s: PlayerSim, inputs: Array) -> void:
	sim = s
	ins = inputs


func step() -> void:
	var tn := sim.time() + GDC.TICK
	while k < ins.size() and ins[k][0] <= tn:
		if ins[k][1]:
			sim.press()
		else:
			sim.release()
		k += 1
	sim.step()


func press_this_tick() -> bool:
	var tn := sim.time() + GDC.TICK
	var j := k
	while j < ins.size() and ins[j][0] <= tn:
		if ins[j][1]:
			return true
		j += 1
	return false


func next_press_time() -> float:
	var tn := sim.time() + GDC.TICK
	var j := k
	while j < ins.size():
		if ins[j][1] and ins[j][0] > tn:
			return ins[j][0]
		j += 1
	return 1.0e9


func clone() -> SimDriver:
	var d := SimDriver.new(sim.clone(), ins)
	d.k = k
	return d


## Re-target this driver at another input list, positioned at the sim's time.
func seek_inputs(inputs: Array) -> void:
	ins = inputs
	var t := sim.time()
	k = 0
	var held := false
	while k < ins.size() and ins[k][0] <= t:
		held = ins[k][1]
		k += 1
	sim.hold = held
