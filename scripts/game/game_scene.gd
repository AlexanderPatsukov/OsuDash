extends Node2D
## Gameplay: loads/generates the level, syncs the 240 Hz simulation to the
## music clock, handles input, camera, effects, death, practice and completion.

const GAME_KEYS := [KEY_SPACE, KEY_UP, KEY_W, KEY_Z, KEY_X, KEY_C, KEY_V, KEY_ENTER]

var params := {}
var entry := {}
var bm: OsuBeatmap
var level: LevelData
var sim: PlayerSim
var judge: Judge
var music: AudioStreamPlayer
var state := "loading"
var prev_state := ""
var practice := false
var auto := false
var autotest := false
var attempts := 0
var clock := 0.0
var clock_stamp := 0
var music_started := false
var input_queue: Array = []
var keys_down := {}
var auto_inputs: Array = []
var auto_k := 0
var checkpoints: Array = []
var last_cp_time := 0.0
var death_timer := 0.0
var complete_timer := 0.0
var cam := Vector2.ZERO
var mirror_v := 1.0
var cur_bg := Color8(40, 125, 255)
var cur_ground := Color8(0, 86, 230)
var cur_line := Color.WHITE
var disp_lo := 0.0
var disp_hi := 1.0e9
var beat_idx := 0
var pulse := 0.0
var jumps_total := 0
var play_time := 0.0
var offset_s := 0.0
var shot_times: Array = []
var _loading_progress := 0.0
var mark_of := {}             # note index -> mark (for hit effects)
var best_label: Label
var toast: Label
var real_input := false
var bench := 0.0              # >0: benchmark for this many seconds of play
var bench_frames := PackedFloat32Array()
var bench_proc := PackedFloat32Array()
var bench_draws := 0
var bench_prims := 0
var bench_t := 0.0
var bench_gen_ms := 0

var gen_thread: Thread
var gen: LevelGenerator

var bg: GDBackground
var pivot: Node2D
var world: Node2D
var renderer: LevelRenderer
var fx: FX
var player: PlayerView
var attempt_label: Label
var hud_layer: CanvasLayer
var hud: HUD
var pause_btn: GDButton
var overlay: CanvasLayer
var loading_ui: Control
var loading_bar: Control
var loading_text: Label
var complete_label: Label
var pause_menu: PauseMenu


func _ready() -> void:
	entry = params.get("entry", {})
	practice = params.get("practice", false)
	auto = params.get("auto", false)
	autotest = params.get("autotest", false)
	if autotest:
		auto = true
		shot_times = params.get("shots", [6.0, 12.0, 20.0, 26.0, 33.0, 41.0, 47.0, 57.0])
	offset_s = float(Game.settings["offset_ms"]) / 1000.0
	Game.stop_menu_music()
	Game.scan_paused = true
	_build_nodes()
	music = AudioStreamPlayer.new()
	music.bus = "Music"
	add_child(music)
	_start_loading()


func _exit_tree() -> void:
	Game.scan_paused = false
	if gen_thread and gen_thread.is_started():
		gen_thread.wait_to_finish()


# ------------------------------------------------------------ setup

func _build_nodes() -> void:
	pivot = Node2D.new()
	add_child(pivot)
	bg = GDBackground.new()
	bg.origin_center = true
	pivot.add_child(bg)
	world = Node2D.new()
	pivot.add_child(world)
	renderer = LevelRenderer.new()
	world.add_child(renderer)
	fx = FX.new()
	world.add_child(fx)
	player = PlayerView.new()
	player.p1 = Game.p1()
	player.p2 = Game.p2()
	world.add_child(player)
	attempt_label = GDUI.label("Attempt 1", 64)
	attempt_label.size = Vector2(700, 100)
	attempt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	world.add_child(attempt_label)
	hud_layer = CanvasLayer.new()
	hud_layer.layer = 10
	add_child(hud_layer)
	hud = HUD.new()
	GDUI.full_rect(hud)
	hud.show_percent = Game.settings["show_percent"]
	hud.show_judgements = Game.settings["show_judgements"]
	hud.show_error_bar = Game.settings["show_error_bar"]
	hud_layer.add_child(hud)
	pause_btn = GDButton.make("icon", Color.WHITE, "pause")
	pause_btn.icon_color = Color(1, 1, 1, 0.75)
	pause_btn.icon_scale = 0.55
	GDUI.place(pause_btn, Vector2(1, 0), Vector2(-42, 38), Vector2(64, 64))
	pause_btn.pressed.connect(_pause)
	hud_layer.add_child(pause_btn)
	complete_label = GDUI.gold_label("Level Complete!", 84)
	GDUI.place(complete_label, Vector2(0.5, 0.5), Vector2(0, -40), Vector2(1100, 140))
	complete_label.visible = false
	complete_label.pivot_offset = Vector2(550, 70)
	hud_layer.add_child(complete_label)
	best_label = GDUI.gold_label("New Best!", 64)
	GDUI.place(best_label, Vector2(0.5, 0.5), Vector2(0, -60), Vector2(1000, 110))
	best_label.pivot_offset = Vector2(500, 55)
	best_label.visible = false
	hud_layer.add_child(best_label)
	toast = GDUI.label("", 26)
	GDUI.place(toast, Vector2(0.5, 1), Vector2(0, -80), Vector2(700, 40))
	toast.modulate.a = 0.0
	hud_layer.add_child(toast)
	overlay = CanvasLayer.new()
	overlay.layer = 20
	add_child(overlay)
	# loading screen
	loading_ui = Control.new()
	GDUI.full_rect(loading_ui)
	overlay.add_child(loading_ui)
	var lbg := GDBackground.new()
	lbg.view_size = get_viewport_rect().size
	lbg.ground_y = get_viewport_rect().size.y * 0.8
	loading_ui.add_child(lbg)
	var t := GDUI.gold_label(entry.get("title", "Loading"), 56)
	t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	GDUI.place(t, Vector2(0.5, 0.5), Vector2(0, -120), Vector2(1100, 80))
	loading_ui.add_child(t)
	var sub := GDUI.label("[%s]  mapped by %s" % [entry.get("version", ""), entry.get("creator", "")], 24)
	GDUI.place(sub, Vector2(0.5, 0.5), Vector2(0, -62), Vector2(1100, 36))
	loading_ui.add_child(sub)
	loading_text = GDUI.label("Building level...", 28)
	GDUI.place(loading_text, Vector2(0.5, 0.5), Vector2(0, 10), Vector2(900, 40))
	loading_ui.add_child(loading_text)
	loading_bar = LoadingBar.new()
	GDUI.place(loading_bar, Vector2(0.5, 0.5), Vector2(0, 70), Vector2(520, 34))
	loading_ui.add_child(loading_bar)


class LoadingBar extends Control:
	var value := 0.0

	func _process(_d: float) -> void:
		queue_redraw()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		draw_colored_polygon(GDDraw.rrect_pts(r.grow(4), 18), Color.BLACK)
		draw_colored_polygon(GDDraw.rrect_pts(r, 14), Color8(50, 50, 50))
		var fw := size.x * clampf(value, 0.0, 1.0)
		if fw > 8.0:
			GDDraw.grad_poly(self, GDDraw.rrect_pts(Rect2(0, 0, fw, size.y), minf(14.0, fw * 0.5)), Color8(130, 255, 80), Color8(50, 170, 20))


func _start_loading() -> void:
	var key := Game.cache_key(entry, int(params.get("seed", 0)))
	if Game.level_cache.has(key):
		var c: Array = Game.level_cache[key]
		bm = c[0]
		level = c[1]
		_on_level_ready()
		return
	if Game.pregen_key == key:
		# already being built in the background (started on the level page)
		gen = Game.pregen_gen
		while Game.pregen_key == key:
			await Game.pregen_finished
		if Game.level_cache.has(key):
			gen = null
			var c2: Array = Game.level_cache[key]
			bm = c2[0]
			level = c2[1]
			_on_level_ready()
			return
	gen = LevelGenerator.new()
	gen_thread = Thread.new()
	gen_thread.start(_gen_worker.bind(String(entry.get("path", "")), Game.tolerance(), int(params.get("seed", 0))))


func _gen_worker(path: String, tol: float, seed_v: int) -> void:
	var tg := Time.get_ticks_msec()
	var r := LevelGenerator.load_or_generate(path, tol, seed_v, gen)
	bench_gen_ms = Time.get_ticks_msec() - tg
	call_deferred("_gen_done", r[0], r[1])


func _gen_done(b: OsuBeatmap, l: LevelData) -> void:
	if gen_thread:
		gen_thread.wait_to_finish()
		gen_thread = null
	if b == null or l == null:
		loading_text.text = "Could not load this beatmap"
		await get_tree().create_timer(2.0).timeout
		Game.goto("select")
		return
	bm = b
	level = l
	var key := Game.cache_key(entry, int(params.get("seed", 0)))
	if Game.level_cache.size() > 6:
		Game.level_cache.clear()
	Game.level_cache[key] = [bm, level]
	for line in level.gen_log:
		print(line)
	_on_level_ready()


func _on_level_ready() -> void:
	var st := Game.load_audio(bm.audio_path())
	if st == null:
		loading_text.text = "Audio file not found: " + bm.audio_file
		await get_tree().create_timer(2.5).timeout
		Game.goto("select")
		return
	music.stream = st
	renderer.setup(level)
	judge = Judge.new(level.notes, bm.od, bm.hp)
	hud.judge = judge
	hud.show_hp = bool(Game.settings["hp_fail"])
	renderer.marks_layer.visible = bool(Game.settings["note_markers"])
	renderer.marks_layer.results = judge.results
	for m in level.marks:
		mark_of[int(m["i"])] = m
	# osu! approach rate -> how early the note markers appear
	var ar := bm.ar
	var pre := 1.2 - 0.15 * (ar - 5.0) if ar >= 5.0 else 1.2 + 0.12 * (5.0 - ar)
	renderer.marks_layer.preempt = clampf(pre, 0.45, 1.4)
	hud.practice = practice
	bench = float(params.get("bench", 0.0))
	if params.get("realinput", false):
		auto = false
		real_input = true
	if bench > 0.0:
		shot_times.clear()
		if not real_input:     # the real-input bench runs like the player's game (VSync per settings)
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
			Engine.max_fps = 0
		var mem_a := OS.get_static_memory_usage()
		gen = null
		Game.pregen_gen = null
		print("BENCH: memory with generator %.0f MB, after dropping it %.0f MB" % [mem_a / 1048576.0, OS.get_static_memory_usage() / 1048576.0])
		print("BENCH: level gen %d ms, %d objects, %d notes, %.0f s long" % [bench_gen_ms, level.objs.size(), level.notes.size(), level.t_end - level.t0])
	if autotest and params.get("spread", false):
		shot_times.clear()
		for k in range(1, 9):
			shot_times.append(level.t0 + (level.t_end - level.t0) * k / 9.0)
	sim = PlayerSim.new()
	sim.record = true
	if auto or real_input:
		auto_inputs = LevelGenerator.make_inputs(level.notes, 0.0, 0.07)
		var jit := float(params.get("jitter", 0.0))
		if jit > 0.0:
			# benchmark: imprecise "human" presses -> 100 / 50 judgements and popups
			var rng := RandomNumberGenerator.new()
			rng.seed = 7
			for k in range(0, auto_inputs.size(), 2):
				var d := rng.randf_range(-jit, jit)
				auto_inputs[k] = [auto_inputs[k][0] + d, true]
				auto_inputs[k + 1] = [maxf(auto_inputs[k + 1][0] + d, auto_inputs[k][0] + 0.004), false]
	var tw := create_tween()
	tw.tween_property(loading_ui, "modulate:a", 0.0, 0.3)
	tw.tween_callback(func(): loading_ui.visible = false)
	_start_attempt(false)


# ------------------------------------------------------------ attempts

func _start_attempt(from_cp: bool) -> void:
	state = "playing"
	if from_cp and not checkpoints.is_empty():
		var cp: Dictionary = checkpoints[checkpoints.size() - 1]
		sim = cp["sim"].clone()
		sim.level = level
		sim.record = true
		judge.restore(cp["judge"])
	else:
		sim.reset_from(level)
		sim.record = true
		judge.reset_to(level.t0)
		attempts += 1
		checkpoints.clear()
		fx.checkpoints.clear()
		last_cp_time = sim.time()
		attempt_label.text = "Attempt %d" % attempts
		attempt_label.visible = true
		var vh := get_viewport_rect().size.y / GDC.BLOCK
		attempt_label.position = GDC.w2s(sim.x + 3.0, sim.lo + 0.3 * vh + 2.6) - Vector2(0, 50)
		Game.get_progress(entry["path"])["attempts"] = int(Game.get_progress(entry["path"])["attempts"]) + 1
	sim.events.clear()
	input_queue.clear()
	sim.hold = not keys_down.is_empty() and not auto
	if auto or real_input:
		auto_k = 0
		while auto_k < auto_inputs.size() and auto_inputs[auto_k][0] <= sim.time():
			auto_k += 1
	clock = sim.time() + offset_s
	clock_stamp = Time.get_ticks_usec()
	music.stop()
	music_started = false
	_maybe_start_music()
	player.visible = true
	player.rot = 0.0
	fx.clear_all()
	_snap_camera()
	mirror_v = -1.0 if sim.mirror else 1.0
	disp_lo = sim.lo
	disp_hi = sim.hi
	beat_idx = 0


func _maybe_start_music() -> void:
	if music_started:
		return
	var song_t := clock - offset_s
	if song_t >= 0.0:
		music.play(song_t)
		music_started = true


func _song_time() -> float:
	return clock + (Time.get_ticks_usec() - clock_stamp) / 1000000.0 - offset_s


func _advance_clock() -> void:
	var now := Time.get_ticks_usec()
	clock += (now - clock_stamp) / 1000000.0
	clock_stamp = now
	if not music_started:
		_maybe_start_music()
	elif music.playing:
		var at := music.get_playback_position() + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency() + offset_s
		var drift := at - clock
		if absf(drift) > 0.08:
			clock = at
		else:
			clock += drift * 0.06


# ------------------------------------------------------------ input

func _unhandled_input(e: InputEvent) -> void:
	if state == "loading":
		return
	if e is InputEventKey and not e.echo:
		if e.keycode == KEY_ESCAPE and e.pressed:
			if state == "playing" or state == "dead":
				_pause()
			elif state == "complete":
				Game.goto("select")
			get_viewport().set_input_as_handled()
			return
		if e.keycode == KEY_R and e.pressed and (state == "playing" or state == "dead"):
			checkpoints.clear()
			fx.checkpoints.clear()
			_start_attempt(false)
			return
		if e.pressed and e.keycode in [KEY_MINUS, KEY_EQUAL, KEY_KP_SUBTRACT, KEY_KP_ADD]:
			# live audio offset tweak (like osu!'s local offset)
			var d := -5 if e.keycode in [KEY_MINUS, KEY_KP_SUBTRACT] else 5
			Game.settings["offset_ms"] = clampi(int(Game.settings["offset_ms"]) + d, -300, 300)
			offset_s = float(Game.settings["offset_ms"]) / 1000.0
			Game.save_settings()
			_toast("Audio offset: %+d ms   (- / + to adjust)" % int(Game.settings["offset_ms"]))
			get_viewport().set_input_as_handled()
			return
		if GAME_KEYS.has(e.keycode):
			_key(e.keycode, e.pressed)
			get_viewport().set_input_as_handled()
	elif e is InputEventMouseButton and (e.button_index == MOUSE_BUTTON_LEFT or e.button_index == MOUSE_BUTTON_RIGHT):
		_key(-e.button_index, e.pressed)
		get_viewport().set_input_as_handled()


func _key(id: int, pressed: bool) -> void:
	if pressed:
		if keys_down.has(id):
			return
		keys_down[id] = true
		if state != "playing" or auto:
			return
		var t := _song_time()
		input_queue.append([t, true])
		judge.on_press(t)
		if Game.settings["hitsounds"]:
			Game.sfx("hit")
	else:
		if not keys_down.has(id):
			return
		keys_down.erase(id)
		if state != "playing" or auto:
			return
		if keys_down.is_empty():
			var t2 := _song_time()
			input_queue.append([t2, false])
			judge.on_release(t2)


# ------------------------------------------------------------ main loop

func _process(delta: float) -> void:
	if bench > 0.0:
		var tp := Time.get_ticks_usec()
		_process_inner(delta)
		_bench_frame(delta, (Time.get_ticks_usec() - tp) / 1000.0)
	else:
		_process_inner(delta)


func _bench_frame(delta: float, proc_ms: float) -> void:
	if state != "playing" and state != "complete" and state != "dead":
		return
	if state == "playing" and sim.time() > level.t0 + 1.0:
		bench_t += delta
		bench_frames.append(delta * 1000.0)
		var frame_s := 1.0 / maxf(DisplayServer.screen_get_refresh_rate(), 30.0) if real_input else 0.004
		if delta > maxf(0.012, frame_s * 1.8) and bench_frames.size() > 5:
			print("BENCH: hitch %.1f ms at t=%.2f x=%.1f" % [delta * 1000.0, sim.time(), sim.x])
		bench_proc.append(proc_ms)
		bench_draws = maxi(bench_draws, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		bench_prims = maxi(bench_prims, int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)))
	if bench_t >= bench or state != "playing":
		bench = 0.0
		var f := bench_frames.duplicate()
		f.sort()
		var p := bench_proc.duplicate()
		p.sort()
		var n := f.size()
		if n == 0:
			print("BENCH: no frames (state %s)" % state)
		else:
			var avg := 0.0
			for v in f:
				avg += v
			avg /= n
			var pavg := 0.0
			for v in p:
				pavg += v
			pavg /= n
			print("BENCH: %d frames over %.1f s, avg %.2f ms (%.0f fps), p99 %.2f ms, max %.2f ms" % [n, bench_t, avg, 1000.0 / avg, f[int(n * 0.99)], f[n - 1]])
			print("BENCH: game logic (_process) avg %.3f ms, p99 %.3f ms, max %.3f ms" % [pavg, p[int(n * 0.99)], p[n - 1]])
			print("BENCH: max draw calls %d, max primitives %d, static memory %.0f MB, video memory %.0f MB" % [bench_draws, bench_prims,
				OS.get_static_memory_usage() / 1048576.0, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
			print("BENCH: end state %s at %.1f s" % [state, sim.time()])
		get_tree().quit()


func _process_inner(delta: float) -> void:
	if real_input and state == "playing":
		# benchmark: feed the autoplay schedule through the real input path
		var now := _song_time()
		while auto_k < auto_inputs.size() and auto_inputs[auto_k][0] <= now:
			var ev := InputEventKey.new()
			ev.keycode = KEY_SPACE
			ev.pressed = auto_inputs[auto_k][1]
			Input.parse_input_event(ev)
			auto_k += 1
	if state == "loading":
		if gen:
			loading_bar.value = gen.progress
		return
	if state == "playing":
		_advance_clock()
		var steps := 0
		while sim.time() + GDC.TICK <= clock - offset_s and steps < 240:
			var tn := sim.time() + GDC.TICK
			if auto:
				while auto_k < auto_inputs.size() and auto_inputs[auto_k][0] <= tn:
					var ev: Array = auto_inputs[auto_k]
					if ev[1]:
						sim.press()
						judge.on_press(ev[0])
					else:
						sim.release()
						judge.on_release(ev[0])
					auto_k += 1
			else:
				while not input_queue.is_empty() and input_queue[0][0] <= tn:
					var ev2: Array = input_queue.pop_front()
					if ev2[1]:
						sim.press()
					else:
						sim.release()
			sim.step()
			steps += 1
			if sim.dead:
				_on_death()
				break
			if sim.finished:
				_on_complete()
				break
		if state == "playing":
			play_time += delta
			judge.update(sim.time())
			renderer.marks_layer.results = judge.results
			if judge.hp <= 0.0 and bool(Game.settings["hp_fail"]) and not auto:
				sim.dead = true
				_on_death()
			_practice_checkpoint()
	elif state == "dead":
		death_timer -= delta
		if death_timer <= 0.0:
			if practice and not checkpoints.is_empty():
				_start_attempt(true)
			else:
				_start_attempt(false)
	elif state == "complete":
		complete_timer -= delta
		if complete_timer <= 0.0 and complete_timer > -100.0:
			complete_timer = -1000.0
			_show_complete()
	_update_visuals(delta)
	if autotest and bench <= 0.0 and float(params.get("bench", 0.0)) <= 0.0:
		_autotest_step()


func _practice_checkpoint() -> void:
	if not practice:
		return
	var t := sim.time()
	if t - last_cp_time < 3.0:
		return
	var stable := sim.on_ground or sim.mode == GDC.SHIP or sim.mode == GDC.WAVE or sim.mode == GDC.UFO
	if not stable or sim.hold:
		return
	last_cp_time = t
	checkpoints.append({"sim": sim.clone(), "judge": judge.snapshot()})
	fx.checkpoints.append(GDC.w2s(sim.x, sim.y))
	if checkpoints.size() > 200:
		checkpoints.pop_front()
		fx.checkpoints.pop_front()


func _on_death() -> void:
	state = "dead"
	death_timer = 0.55 if practice else 1.0
	music.stop()
	Game.sfx("explode")
	player.visible = false
	fx.explode(GDC.w2s(sim.x, sim.y), Game.p1(), Game.p2())
	fx.trail.clear()
	var pr := Game.get_progress(entry["path"])
	var pct := clampf(sim.x / level.end_x, 0.0, 1.0)
	if practice:
		pr["practice"] = maxf(float(pr["practice"]), pct)
	else:
		if pct > float(pr["best"]) + 0.005 and pct >= 0.03 and not auto:
			_show_new_best(pct)
		pr["best"] = maxf(float(pr["best"]), pct)
	pr["jumps"] = int(pr.get("jumps", 0)) + sim.jumps
	jumps_total += sim.jumps
	Game.save_progress()


func _toast(text: String) -> void:
	toast.text = text
	toast.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(1.2)
	tw.tween_property(toast, "modulate:a", 0.0, 0.4)


func _show_new_best(pct: float) -> void:
	death_timer = maxf(death_timer, 1.5)
	best_label.text = "New Best!  %d%%" % int(pct * 100.0)
	best_label.visible = true
	best_label.modulate.a = 1.0
	best_label.scale = Vector2(0.3, 0.3)
	var tw := create_tween()
	tw.tween_property(best_label, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.6)
	tw.tween_property(best_label, "modulate:a", 0.0, 0.3)
	tw.tween_callback(func(): best_label.visible = false)
	Game.sfx("checkpoint", 1.3)


func _on_complete() -> void:
	state = "complete"
	complete_timer = 2.2
	Game.sfx("complete")
	jumps_total += sim.jumps
	player.visible = false
	var p := GDC.w2s(sim.x, sim.y)
	fx.burst(p, Game.p1(), 40, 1100.0, 14.0, 1.2)
	fx.burst(p, Color.WHITE, 30, 800.0, 10.0, 1.0, 1)
	fx.ring(p, 20.0, 400.0, 0.8, Color.WHITE, 10.0)
	hud.flash = 1.0
	complete_label.visible = true
	complete_label.scale = Vector2(0.2, 0.2)
	create_tween().tween_property(complete_label, "scale", Vector2.ONE, 0.7).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	var pr := Game.get_progress(entry["path"])
	var new_best := false
	if practice:
		pr["practice"] = 1.0
	else:
		pr["best"] = 1.0
		pr["done"] = true
		if judge.accuracy() > float(pr.get("acc", 0.0)):
			pr["acc"] = judge.accuracy()
			pr["grade"] = judge.grade()
			new_best = true
	Game.save_progress()
	set_meta("new_best", new_best)


func _show_complete() -> void:
	complete_label.visible = false
	var cs := CompleteScreen.new()
	cs.stats = {
		"name": "%s [%s]" % [entry.get("title", ""), entry.get("version", "")],
		"attempts": attempts, "jumps": jumps_total, "time": play_time,
		"acc": judge.accuracy(), "grade": judge.grade(), "c300": judge.c300, "c100": judge.c100,
		"c50": judge.c50, "miss": judge.cmiss, "combo": judge.max_combo,
		"new_best": get_meta("new_best", false),
	}
	cs.replay.connect(func():
		cs.queue_free()
		attempts = 0
		jumps_total = 0
		play_time = 0.0
		_start_attempt(false))
	cs.exit_menu.connect(func(): Game.goto("select"))
	overlay.add_child(cs)


func _pause() -> void:
	if state != "playing" and state != "dead":
		return
	prev_state = state
	state = "paused"
	music.stream_paused = true
	var pr := Game.get_progress(entry["path"])
	pause_menu = PauseMenu.new()
	pause_menu.level_name = "%s [%s]" % [entry.get("title", ""), entry.get("version", "")]
	pause_menu.best = float(pr["best"])
	pause_menu.best_practice = float(pr["practice"])
	pause_menu.practice = practice
	pause_menu.resume.connect(_resume)
	pause_menu.restart.connect(func():
		_close_pause()
		checkpoints.clear()
		fx.checkpoints.clear()
		_start_attempt(false))
	pause_menu.toggle_practice.connect(func():
		_close_pause()
		practice = not practice
		hud.practice = practice
		checkpoints.clear()
		fx.checkpoints.clear()
		_start_attempt(false))
	pause_menu.exit_menu.connect(func():
		Game.save_progress()
		Game.goto("select"))
	overlay.add_child(pause_menu)


func _close_pause() -> void:
	if pause_menu:
		pause_menu.queue_free()
		pause_menu = null
	music.stream_paused = false


func _resume() -> void:
	_close_pause()
	state = prev_state
	clock_stamp = Time.get_ticks_usec()
	keys_down.clear()
	sim.hold = false


# ------------------------------------------------------------ visuals

func _snap_camera() -> void:
	var target := _cam_target()
	cam = target


func _cam_target() -> Vector2:
	var vs := get_viewport_rect().size
	var vw := vs.x / GDC.BLOCK
	var vh := vs.y / GDC.BLOCK
	var tx := sim.x + vw * 0.2
	var ty := 0.0
	if sim.hi < 1.0e8:
		ty = (sim.lo + sim.hi) * 0.5
		if sim.hi - sim.lo > vh - 1.0:
			ty = clampf(sim.y, sim.lo + vh * 0.5 - 0.5, sim.hi - vh * 0.5 + 0.5)
		# corridors: frame the actual passage (walls) instead of the mode bounds
		var acc := 0.0
		var cnt := 0
		var xs := sim.x - 1.0
		while xs < sim.x + vw * 0.55:
			var f := level.wall_value_floor(xs)
			var c := level.wall_value_ceil(xs)
			var lo_v := f if f > LevelData.NONE_FLOOR * 0.5 else sim.lo
			var hi_v := c if c < LevelData.NONE_CEIL * 0.5 else sim.hi
			if lo_v > sim.lo + 0.01 or hi_v < sim.hi - 0.01:
				acc += (lo_v + hi_v) * 0.5
				cnt += 1
			xs += 1.0
		if cnt > 3:
			var mid := acc / cnt
			ty = clampf(mid, minf(ty, sim.lo + vh * 0.5 - 4.0), maxf(ty, sim.hi - vh * 0.5 + 4.0))
			ty = clampf(ty, sim.y - vh * 0.3, sim.y + vh * 0.3)
	else:
		var base := sim.lo + 0.3 * vh
		ty = maxf(base, sim.y - 0.05 * vh)
		if cam.y > base and sim.y > cam.y - 0.3 * vh and sim.y < cam.y + 0.2 * vh:
			ty = maxf(base, cam.y)
	return Vector2(tx, ty)


func _update_visuals(delta: float) -> void:
	if level == null or sim == null:
		return
	var vs := get_viewport_rect().size
	pivot.position = vs * 0.5
	bg.view_size = vs
	var target := _cam_target()
	cam.x = target.x
	cam.y = lerpf(cam.y, target.y, minf(1.0, delta * 3.5))
	world.position = Vector2(-cam.x * GDC.BLOCK, cam.y * GDC.BLOCK)
	# mirror
	var mt := -1.0 if sim.mirror else 1.0
	mirror_v = move_toward(mirror_v, mt, delta * 4.0)
	pivot.scale.x = mirror_v if absf(mirror_v) > 0.02 else 0.02
	# beat pulse
	var t := sim.time()
	while beat_idx < level.beat_times.size() and level.beat_times[beat_idx] <= t:
		beat_idx += 1
	if beat_idx > 0:
		var since := t - level.beat_times[beat_idx - 1]
		pulse = exp(-since * 7.0)
	else:
		pulse = 0.0
	var kiai := level.is_kiai(t)
	# colours
	var sec := level.section_at(sim.x)
	if not sec.is_empty():
		var sc: Array = GDC.SCHEMES[sec["scheme"]]
		var tb: Color = sc[0]
		var tg: Color = sc[1]
		if kiai:
			tb = tb.lightened(0.12)
			tg = tg.lightened(0.08)
		var k := minf(1.0, delta * 2.5)
		cur_bg = cur_bg.lerp(tb, k)
		cur_ground = cur_ground.lerp(tg, k)
	bg.bg_color = cur_bg
	bg.ground_color = cur_ground
	bg.pulse = pulse if kiai else pulse * 0.3
	bg.kiai_target = 1.0 if kiai else 0.0
	bg.cam_x = cam.x * GDC.BLOCK
	bg.cam_y = cam.y * GDC.BLOCK
	disp_lo = lerpf(disp_lo, sim.lo, minf(1.0, delta * 8.0))
	if sim.hi > 1.0e8:
		disp_hi = 1.0e9
	elif disp_hi > 1.0e8:
		disp_hi = sim.hi + vs.y / GDC.BLOCK
	else:
		disp_hi = lerpf(disp_hi, sim.hi, minf(1.0, delta * 8.0))
	bg.ground_y = -(disp_lo - cam.y) * GDC.BLOCK
	bg.ceil_y = -(disp_hi - cam.y) * GDC.BLOCK if disp_hi < 1.0e8 else -1.0e9
	renderer.set_line_color(Color.WHITE)
	var vw := vs.x / GDC.BLOCK
	renderer.update_view(cam.x - vw * 0.5 - 1.0, cam.x + vw * 0.5 + 1.0, t, pulse, sim.used)
	# player + effects
	if state == "playing" or state == "paused":
		player.update_from(sim, delta if state == "playing" else 0.0)
		if state == "playing":
			_player_fx()
	_consume_events()
	fx.step(delta)
	hud.progress = clampf(sim.x / maxf(level.end_x, 1.0), 0.0, 1.0)
	var ps := pivot.position + Vector2((sim.x - cam.x) * GDC.BLOCK * pivot.scale.x, -(sim.y - cam.y) * GDC.BLOCK)
	hud.player_screen = ps
	if judge:
		for p in judge.popups:
			hud.add_popup(p[0])
		judge.popups.clear()
		for h in judge.hits:
			_hit_fx(h[0], h[1])
		judge.hits.clear()
	hud.step(delta)
	if attempt_label.visible and attempt_label.position.x < (cam.x - vw) * GDC.BLOCK:
		attempt_label.visible = false


## osu!-style hit burst at the note marker in its combo colour.
func _hit_fx(ni: int, j: int) -> void:
	if j <= 0 or not mark_of.has(ni) or not renderer.marks_layer.visible:
		return
	var m: Dictionary = mark_of[ni]
	var ml := renderer.marks_layer
	var nd: Dictionary = level.notes[ni]
	var col: Color = ml.colours[int(nd.get("cc", 0)) % ml.colours.size()]
	var p := GDC.w2s(m["x"], m["y"])
	fx.ring(p, 22.0, 70.0 if j == 300 else 50.0, 0.28, col.lightened(0.3), 5.0)
	if j == 300 and not GDDraw.low_detail:
		fx.burst(p, col.lightened(0.4), 6, 220.0, 6.0, 0.3, 1)


func _player_fx() -> void:
	var p := GDC.w2s(sim.x, sim.y)
	var h := sim.half() * GDC.BLOCK
	match sim.mode:
		GDC.CUBE, GDC.ROBOT, GDC.SPIDER, GDC.BALL:
			fx.trail_on = false
			if sim.on_ground and Engine.get_process_frames() % 2 == 0 and not GDDraw.low_detail:
				fx.drag(p + Vector2(-h, h * sim.gs), Game.p2().lerp(Color.WHITE, 0.4), sim.gs)
		GDC.SHIP, GDC.UFO:
			fx.trail_on = false
			if not GDDraw.low_detail:
				fx.fire(p + Vector2(-h * 1.1, h * 0.3 * sim.gs), Color8(255, 180, 60) if sim.hold else Color8(255, 120, 40))
		GDC.WAVE:
			fx.trail_on = true
	if sim.mode == GDC.WAVE:
		fx.trail_col = Game.p2()
		fx.trail_width = 14.0 if not sim.is_mini else 9.0
		fx.push_trail(p)
	elif fx.trail.size() > 0:
		fx.trail.remove_at(0)


func _consume_events() -> void:
	if sim == null:
		return
	for ev in sim.events:
		var kind: String = ev[0]
		var p := GDC.w2s(ev[2], ev[3])
		match kind:
			"orb":
				var o: LevelData.Obj = level.objs[ev[1]]
				var col: Color = GDC.ORB_COLORS[o.kind]
				fx.ring(GDC.w2s(o.data["cx"], o.data["cy"]), 20.0, 90.0, 0.35, col, 8.0)
				fx.burst(GDC.w2s(o.data["cx"], o.data["cy"]), col, 10, 300.0, 8.0, 0.4, 1)
			"pad":
				var o2: LevelData.Obj = level.objs[ev[1]]
				fx.ring(GDC.w2s(o2.x + 0.5, o2.y + 0.2), 10.0, 70.0, 0.3, GDC.PAD_COLORS[o2.kind], 6.0)
			"portal":
				var o3: LevelData.Obj = level.objs[ev[1]]
				fx.ring(GDC.w2s(o3.x, o3.y), 30.0, 160.0, 0.45, GDDraw.portal_color(o3.kind, o3.data), 10.0)
				if o3.kind == GDC.PORTAL_MODE:
					player.squash = 1.0
			"land":
				pass
	sim.events.clear()


# ------------------------------------------------------------ autotest (screenshots)

func _autotest_step() -> void:
	if state == "loading" or sim == null:
		return
	if not shot_times.is_empty() and sim.time() >= float(shot_times[0]):
		var t: float = shot_times.pop_front()
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var dir := ProjectSettings.globalize_path("res://").path_join("shots")
		DirAccess.make_dir_recursive_absolute(dir)
		img.save_png(dir.path_join("shot_%05.1f.png" % t))
		print("screenshot at ", t, " mode=", GDC.MODE_NAMES[sim.mode])
	if shot_times.is_empty() or state == "complete" or state == "dead":
		if state == "dead":
			print("AUTOTEST: died at x=%.1f t=%.2f" % [sim.x, sim.time()])
		elif state == "complete":
			print("AUTOTEST: complete")
		if shot_times.is_empty() or state != "playing":
			autotest = false
			await get_tree().create_timer(0.5).timeout
			get_tree().quit()
