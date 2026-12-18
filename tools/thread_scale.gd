extends RefCounted
## Which GDScript operations scale across worker threads? Runs the same work
## on 1 task and on 8 parallel tasks and prints per-task time.
## Run: godot --path . -- --threadscale <map.osu>   (works in exported builds too)

var level: LevelData
var bm: OsuBeatmap
var intended: Array


func run(path: String) -> void:
	bm = OsuParser.parse_file(path)
	var gen := LevelGenerator.new()
	gen.threads = false
	level = gen.generate(bm, {})
	intended = LevelGenerator.make_inputs(level.notes, 0.0, 0.07)
	for name in ["arith", "obj_alloc", "array_tmp", "member_read", "sim_step", "sim_step_noobjs"]:
		_measure(name)


func _measure(name: String) -> void:
	var one := _run(name, 1)
	var many := _run(name, 8)
	print("%-16s 1 task: %5d ms   8 tasks: %5d ms per task  (x%.1f slower)" % [name, one, many, float(many) / maxf(one, 1)])


func _run(name: String, n: int) -> int:
	var durs := PackedInt64Array()
	durs.resize(n)
	var gid := WorkerThreadPool.add_group_task(func(i: int) -> void:
		var t := Time.get_ticks_usec()
		_work(name)
		durs[i] = Time.get_ticks_usec() - t, n, -1, true)
	WorkerThreadPool.wait_for_group_task_completion(gid)
	var s := 0
	for d in durs:
		s += d
	return int(s / n / 1000)


class Thing:
	var a := 1.0
	var b := 2.0


func _work(name: String) -> void:
	match name:
		"arith":
			var acc := 0.0
			for i in 3000000:
				acc += sin(i * 0.001) * 0.5
		"obj_alloc":
			for i in 300000:
				var t := Thing.new()
				t.a += 1.0
		"array_tmp":
			for i in 300000:
				var a := [i, 2.0]
				a[0] = 3
		"member_read":
			var th := Thing.new()
			var acc := 0.0
			for i in 3000000:
				acc += th.a
		"sim_step":
			var lv := level.sim_copy()
			var sim := PlayerSim.new()
			sim.reset_from(lv)
			var drv := SimDriver.new(sim, intended)
			var g := 0
			while not sim.finished and not sim.dead and g < 20000:
				drv.step()
				g += 1
		"sim_step_noobjs":
			var lv2 := level.sim_copy()
			for b in lv2.buckets.size():
				lv2.buckets[b] = []
			lv2.wall_floor.fill(LevelData.NONE_FLOOR)
			lv2.wall_ceil.fill(LevelData.NONE_CEIL)
			var sim2 := PlayerSim.new()
			sim2.reset_from(lv2)
			var drv2 := SimDriver.new(sim2, intended)
			var g2 := 0
			while not sim2.finished and not sim2.dead and g2 < 20000:
				drv2.step()
				g2 += 1
