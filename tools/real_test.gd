extends RefCounted
## Generates levels for random maps from the library and checks audio loading.

static func run(tree: SceneTree, n: int) -> void:
	var lib: Array = Game.library
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var fails := 0
	var audio_fail := 0
	var punish := {}
	for k in n:
		var e: Dictionary = lib[rng.randi() % lib.size()]
		var bm := OsuParser.parse_file(e["path"])
		if bm == null:
			print("PARSE FAIL ", e["path"])
			continue
		var st := Game.load_audio(bm.audio_path())
		var alen := st.get_length() if st else 0.0
		if st == null or alen <= 0.0:
			audio_fail += 1
		var t := Time.get_ticks_msec()
		var gen := LevelGenerator.new()
		var lvl := gen.generate(bm, {"tolerance": 0.045})
		if lvl == null:
			print("GEN NULL ", e["path"])
			continue
		var ms := Time.get_ticks_msec() - t
		var ok: bool = lvl.stats.get("autoplay_ok", false)
		if not ok:
			fails += 1
		var modes := {}
		for s in lvl.sections:
			modes[GDC.MODE_NAMES[s["mode"]]] = true
		for trial in 6:
			var ni := rng.randi_range(1, gen.notes.size() - 2)
			var src := gen.build_inputs(0.0, 0.07)
			var ins: Array = []
			for i in range(0, src.size(), 2):
				if i / 2 != ni:
					ins.append(src[i]); ins.append(src[i + 1])
			var died := not gen.run_check(ins)
			var sec := lvl.section_at(0.0)
			for sx in lvl.sections:
				if gen.notes[ni]["t"] >= sx["t0"]:
					sec = sx
			var m: String = GDC.MODE_NAMES[sec["mode"]]
			if not punish.has(m):
				punish[m] = [0, 0]
			punish[m][0] += 1 if died else 0
			punish[m][1] += 1
		var enf := ""
		for l in lvl.gen_log:
			if l.begins_with("enforcement"):
				enf = l.substr(13)
		print("%-50s objs %4d len %5.1fs gen %5dms auto=%s %s" % [
			("%s - %s [%s]" % [bm.artist, bm.title, bm.version]).substr(0, 50), bm.objects.size(), bm.length_s(),
			ms, ok, enf])
	print("AUTOPLAY FAILS: %d  AUDIO FAILS: %d" % [fails, audio_fail])
	for m in punish:
		print("  punish %-7s %d/%d" % [m, punish[m][0], punish[m][1]])
	tree.quit()
