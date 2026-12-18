extends SceneTree
## Generates one map and prints the generation log + timing profile.
## usage: godot --headless --path . --script tools/prof_gen.gd -- <map.osu>

func _init() -> void:
	var path := OS.get_cmdline_user_args()[0]
	var bm := OsuParser.parse_file(path)
	var gen := LevelGenerator.new()
	gen.threads = OS.get_environment("GEN_THREADS") != "0"
	var t := Time.get_ticks_msec()
	var lvl := gen.generate(bm, {})
	var ms := Time.get_ticks_msec() - t
	for line in lvl.gen_log:
		if not line.begins_with("sec "):
			print(line)
	print("TOTAL %d ms  (%d notes, %d objects)" % [ms, lvl.notes.size(), lvl.objs.size()])
	quit(0)
