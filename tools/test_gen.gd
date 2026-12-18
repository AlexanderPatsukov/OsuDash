extends SceneTree
## Headless check: builds the demo map, generates the level, verifies autoplay.
## Usage: godot --headless --path . --script res://tools/test_gen.gd [-- file.osu]

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var path := ""
	if args.size() > 0:
		path = args[0]
	else:
		path = DemoMap.ensure(ProjectSettings.globalize_path("user://songs/osudash_demo"))
	print("map: ", path)
	var t := Time.get_ticks_msec()
	var bm := OsuParser.parse_file(path)
	if bm == null:
		print("PARSE FAILED")
		quit(1)
		return
	print("objects: %d  len %.1fs  bpm %.0f  stars~%.2f" % [bm.objects.size(), bm.length_s(), bm.main_bpm(), bm.estimate_stars()])
	print("parse ms: ", Time.get_ticks_msec() - t)
	t = Time.get_ticks_msec()
	var gen := LevelGenerator.new()
	var lvl := gen.generate(bm, {})
	print("generate ms: ", Time.get_ticks_msec() - t)
	for l in lvl.gen_log:
		print("  ", l)
	var counts := {}
	for o in lvl.objs:
		if o.removed:
			continue
		counts[o.type] = counts.get(o.type, 0) + 1
	print("objects by type: ", counts)
	var walls := 0
	for v in lvl.wall_floor:
		if v > -1e8:
			walls += 1
	for v in lvl.wall_ceil:
		if v < 1e8:
			walls += 1
	print("wall samples: ", walls, "  end_x: ", lvl.end_x)
	# punish check: skipping every 5th note should die somewhere
	var ins: Array = []
	var k := 0
	var src := gen.build_inputs(0.0, 0.07)
	var i := 0
	while i < src.size():
		if k % 5 != 3:
			ins.append(src[i])
			ins.append(src[i + 1])
		k += 1
		i += 2
	print("skip-notes run survives: ", gen.run_check(ins), " (should be false)")
	print("no-input run survives: ", gen.run_check([]), " (should be false)")
	quit(0)
