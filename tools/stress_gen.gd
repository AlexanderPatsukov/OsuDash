extends SceneTree
## Generates many synthetic osu! maps with realistic patterns and checks that
## every generated level is beatable with the intended input and punishes misses.

func _init() -> void:
	var rng := RandomNumberGenerator.new()
	var fails := 0
	var total_ms := 0
	var mode_counts := {}
	var punish := {}
	var n := 24
	for k in n:
		rng.seed = 1000 + k
		var bpm := rng.randf_range(110.0, 240.0)
		var text := make_map(rng, bpm, k)
		var bm := OsuParser.parse_text(text)
		var t := Time.get_ticks_msec()
		var gen := LevelGenerator.new()
		var lvl := gen.generate(bm, {"seed": k})
		var ms := Time.get_ticks_msec() - t
		total_ms += ms
		var ok: bool = lvl.stats.get("autoplay_ok", false)
		var early := gen.run_check(gen.build_inputs(-0.03, 0.07))
		var late := gen.run_check(gen.build_inputs(0.03, 0.07))
		var skip := false
		# punishment: skip single notes and see whether the player dies
		for trial in 12:
			var ni := rng.randi_range(1, gen.notes.size() - 2)
			var nt: float = gen.notes[ni]["t"]
			var skip_ins: Array = []
			var src := gen.build_inputs(0.0, 0.07)
			var i := 0
			var c := 0
			while i < src.size():
				if c != ni:
					skip_ins.append(src[i]); skip_ins.append(src[i + 1])
				c += 1
				i += 2
			var died := not gen.run_check(skip_ins)
			var sec := {}
			for sx in lvl.sections:
				if nt >= sx["t0"]:
					sec = sx
			var mname: String = GDC.MODE_NAMES[sec["mode"]]
			if not punish.has(mname):
				punish[mname] = [0, 0]
			punish[mname][0] += 1 if died else 0
			punish[mname][1] += 1
		for s in lvl.sections:
			mode_counts[GDC.MODE_NAMES[s["mode"]]] = mode_counts.get(GDC.MODE_NAMES[s["mode"]], 0) + 1
		var repairs := ""
		for l in lvl.gen_log:
			if l.begins_with("verify var") or l.begins_with("unrep") or l.begins_with("enforcement"):
				repairs += l + "; "
		print("map %2d bpm %3d objs %4d len %5.1fs gen %5dms auto=%s early=%s late=%s  %s" % [k, bpm, bm.objects.size(), bm.length_s(), ms, ok, early, late, repairs])
		if not ok:
			fails += 1
	print("FAILS: ", fails, "  avg gen ms: ", total_ms / n)
	print("modes: ", mode_counts)
	for m in punish:
		print("  punish %-7s %d/%d" % [m, punish[m][0], punish[m][1]])
	quit(0)


static func make_map(rng: RandomNumberGenerator, bpm: float, k: int) -> String:
	var beat := 60000.0 / bpm
	var sv_mult := rng.randf_range(1.2, 2.4)
	var lines := PackedStringArray(["osu file format v14", "[General]", "AudioFilename: a.mp3", "Mode: %d" % (3 if k % 6 == 5 else 0),
		"[Metadata]", "Title:Stress %d" % k, "Artist:Test", "Creator:Bot", "Version:Hard",
		"[Difficulty]", "OverallDifficulty:%d" % rng.randi_range(4, 9), "SliderMultiplier:%s" % sv_mult, "[TimingPoints]",
		"%d,%s,4,2,0,60,1,0" % [800, beat]])
	lines.append("[HitObjects]")
	var t := 1500.0
	var end_t := 1500.0 + rng.randf_range(60000.0, 150000.0)
	while t < end_t:
		var pat := rng.randi_range(0, 9)
		var cnt := rng.randi_range(4, 16)
		for j in cnt:
			match pat:
				0, 1:  # 1/2 jumps
					lines.append("100,100,%d,1,0" % int(t)); t += beat * 0.5
				2:  # 1/1 notes
					lines.append("100,100,%d,1,0" % int(t)); t += beat
				3:  # 1/4 stream
					lines.append("100,100,%d,1,0" % int(t)); t += beat * 0.25
				4, 5:  # sliders of 1/2..2 beats
					var bl: float = [0.5, 1.0, 1.5, 2.0][rng.randi_range(0, 3)]
					var length := sv_mult * 100.0 * bl
					lines.append("100,100,%d,2,0,L|200:100,1,%s" % [int(t), length]); t += beat * (bl + 0.5)
				6:  # kicksliders
					lines.append("100,100,%d,2,0,L|120:100,1,%s" % [int(t), sv_mult * 100.0 * 0.25]); t += beat * 0.5
				7:  # repeat slider
					lines.append("100,100,%d,2,0,L|200:100,2,%s" % [int(t), sv_mult * 100.0 * 0.5]); t += beat * 1.5
				8:  # triplets
					lines.append("100,100,%d,1,0" % int(t)); t += beat * (0.25 if j % 3 != 2 else 0.5)
				9:
					if j == 0:
						lines.append("256,192,%d,12,0,%d" % [int(t), int(t + beat * 4)]); t += beat * 5
					else:
						lines.append("100,100,%d,1,0" % int(t)); t += beat
		if rng.randf() < 0.15:
			t += beat * rng.randi_range(4, 12)
	return "\n".join(lines)
