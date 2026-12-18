extends SceneTree
## Prints details about deaths of early/late variants for specific stress maps.

func _init() -> void:
	var stress = load("res://tools/stress_gen.gd")
	for k in [7]:
		var rng := RandomNumberGenerator.new()
		rng.seed = 1000 + k
		var bpm := rng.randf_range(110.0, 240.0)
		var text: String = stress.make_map(rng, bpm, k)
		var bm := OsuParser.parse_text(text)
		var gen := LevelGenerator.new()
		var lvl := gen.generate(bm, {"seed": k})
		for sh in [-0.03, 0.03]:
			var sim := PlayerSim.new()
			sim.reset_from(lvl)
			var drv := SimDriver.new(sim, gen.build_inputs(sh, 0.07))
			while not sim.finished and not sim.dead:
				drv.step()
			if sim.dead:
				var sec := lvl.section_at(sim.x)
				var cause := "wall%s" % (" ceil" if sim.death_wall_ceil else " floor") if sim.death_wall >= 0 else "obj type %d" % lvl.objs[sim.death_obj].type
				# nearest note
				var best := 9.0
				for nn in gen.notes:
					if absf(nn["t"] - sim.time()) < absf(best):
						best = nn["t"] - sim.time()
				print("map %d shift %+.2f died t=%.2f x=%.1f y=%.2f mode=%s sec_mode=%s cause=%s ground=%s hold=%s nearest_note_dt=%.3f" % [
					k, sh, sim.time(), sim.x, sim.y, GDC.MODE_NAMES[sim.mode], GDC.MODE_NAMES[sec["mode"]], cause, sim.on_ground, sim.hold, best])
	quit(0)
