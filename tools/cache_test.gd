extends SceneTree
## Generated level must survive a save/load round trip unchanged (autoplay still passes).

func _init() -> void:
	var path := ProjectSettings.globalize_path("user://songs/osudash_demo").path_join("OsuDash - Tutorial (OsuDash) [Hard].osu")
	var bm := OsuParser.parse_file(path)
	var gen := LevelGenerator.new()
	var lvl := gen.generate(bm, {})
	lvl.save("user://levels/_test.lvl")
	var t := Time.get_ticks_msec()
	var l2 := LevelData.load_from("user://levels/_test.lvl")
	print("load ms: ", Time.get_ticks_msec() - t, " objs ", l2.objs.size(), " marks ", l2.marks.size())
	var sim := PlayerSim.new()
	sim.reset_from(l2)
	var drv := SimDriver.new(sim, LevelGenerator.make_inputs(l2.notes, 0.0, 0.07))
	while not sim.finished and not sim.dead:
		drv.step()
	print("autoplay on loaded level: ", sim.finished and not sim.dead)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://levels/_test.lvl"))
	quit(0)
