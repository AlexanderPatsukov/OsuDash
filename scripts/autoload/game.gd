extends Node
## Global state: settings, song library, progress, scene switching, sound.

signal library_changed
signal scan_status(text)

const SONGS_DIR := "user://songs"
const LIB_FILE := "user://library.json"
const SETTINGS_FILE := "user://settings.cfg"
const PROGRESS_FILE := "user://progress.json"
const LIB_VERSION := 3
const SKIP_EXT := ["mp4", "avi", "flv", "wmv", "mkv", "webm", "mov"]

var root: Node
var current: Node
var settings := {
	"music_volume": 0.8,
	"sfx_volume": 0.7,
	"offset_ms": 0,
	"leniency": 1,
	"show_judgements": true,
	"show_error_bar": true,
	"show_percent": true,
	"fullscreen": false,
	"vsync": true,
	"p1": 0,
	"p2": 3,
	"hitsounds": false,
	"auto_retry": true,
	"hp_fail": true,
	"note_markers": true,
	"low_detail": false,
	"folders": [],
}
var library: Array = []
var progress := {}
var level_cache := {}
var scanning := false
var last_selected := ""
var search_text := ""
var menu_music: AudioStreamPlayer
var menu_music_path := ""
var _sfx := {}
var _sfx_players: Array = []
var _scan_thread: Thread
var _scan_abort := false
## Set while a level is being played: the background library scan waits, so
## its worker threads don't steal frames (it caused ~70 ms hitches mid-song).
var scan_paused := false
var _rescan_pending := false
var _lib_paths := {}
var _last_lib_emit := 0
var _fade: ColorRect
var _fade_layer: CanvasLayer


func boot(r: Node) -> void:
	root = r
	_load_settings()
	_load_progress()
	_setup_audio()
	_apply_display()
	_fade_layer = CanvasLayer.new()
	_fade_layer.layer = 100
	add_child(_fade_layer)
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	GDUI.full_rect(_fade)
	_fade_layer.add_child(_fade)
	get_window().files_dropped.connect(_on_files_dropped)
	DirAccess.make_dir_recursive_absolute(SONGS_DIR)
	DemoMap.ensure(ProjectSettings.globalize_path(SONGS_DIR.path_join("osudash_demo")))
	var demo := find_demo()
	if not demo.is_empty():
		_insert_sorted(demo)
	var to_import := PackedStringArray()
	for a in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		var ext := a.get_extension().to_lower()
		if (ext == "osz" or ext == "osu") and FileAccess.file_exists(a):
			to_import.append(a)
	var debug_run := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			debug_run = true     # test / tool runs take map paths as arguments: never import them
	if not to_import.is_empty() and not debug_run:
		import_paths(to_import)
	var args := OS.get_cmdline_user_args()
	if not args.has("--bench") or args.has("--withscan"):
		rescan(true)
	if args.has("--threadscale"):
		load("res://tools/thread_scale.gd").new().run(args[args.find("--threadscale") + 1])
		get_tree().quit()
		return
	if args.has("--memtest"):
		var t0m := Time.get_ticks_msec()
		var m0 := OS.get_static_memory_usage()
		while scanning:
			await scan_status
		await get_tree().create_timer(1.0).timeout
		print("MEMTEST: %d maps, scan/load %d ms, static memory %.0f MB (before library %.0f MB)" % [
			library.size(), Time.get_ticks_msec() - t0m, OS.get_static_memory_usage() / 1048576.0, m0 / 1048576.0])
		goto("select")
		await get_tree().create_timer(2.0).timeout
		var sel = current
		var t1 := Time.get_ticks_usec()
		for i in 120:
			sel.list.target += 104.0 * 3.0
			await get_tree().process_frame
		var tq := Time.get_ticks_usec()
		sel.search.text = "camellia"
		sel._refilter()
		print("MEMTEST: search over %d maps took %.0f ms (%d hits)" % [library.size(), (Time.get_ticks_usec() - tq) / 1000.0, sel.list.items.size()])
		print("MEMTEST: song list 120 scroll frames avg %.2f ms, memory %.0f MB" % [
			(Time.get_ticks_usec() - t1) / 120000.0, OS.get_static_memory_usage() / 1048576.0])
		get_tree().quit()
		return
	if args.has("--realtest"):
		while library.size() < 1000:
			await scan_status
		load("res://tools/real_test.gd").run(get_tree(), 15)
		return
	if args.has("--scantest"):
		var t0 := Time.get_ticks_msec()
		var first := true
		while scanning:
			await scan_status
			if first and library.size() > 3:
				first = false
				print("first maps visible after %d ms (%d maps)" % [Time.get_ticks_msec() - t0, library.size()])
		print("scan done in %d ms, %d maps" % [Time.get_ticks_msec() - t0, library.size()])
		get_tree().quit()
		return
	if args.has("--list"):
		await library_changed
		for e in library:
			print("LIB: %s - %s [%s] stars=%.2f len=%.0f" % [e["artist"], e["title"], e["version"], e["stars"], e["length"]])
		get_tree().quit()
		return
	if args.has("--check"):
		var CheckAll = load("res://tools/check_all.gd")
		var bad := 0
		for p in CheckAll.scan("res://scripts"):
			var s: Script = load(p)
			if s == null or not s.can_instantiate():
				print("FAILED: ", p)
				bad += 1
		print("checked, failures: ", bad)
		get_tree().quit()
		return
	if args.has("--uishots"):
		_ui_shots()
		return
	if args.has("--autotest"):
		var e := find_demo()
		var mi := args.find("--map")
		if mi >= 0 and mi + 1 < args.size():
			var bmm := OsuParser.parse_file(args[mi + 1])
			if bmm:
				e = make_entry(bmm)
		if args.has("--hard"):
			var bmh := OsuParser.parse_file(String(e["path"]).replace("[Demo]", "[Hard]"))
			if bmh:
				e = make_entry(bmh)
		if args.has("--pregen"):
			pregen(e, 0)   # exercise the "Play while the level is still building" path
		if args.has("--low"):
			settings["low_detail"] = true
			_apply_display()
		var ji := args.find("--jitter")
		var bi := args.find("--bench")
		goto("game", {"entry": e, "autotest": true, "practice": false, "spread": mi >= 0,
			"jitter": float(args[ji + 1]) if ji >= 0 else 0.0,
			"realinput": args.has("--realinput"),
			"bench": float(args[bi + 1]) if bi >= 0 and bi + 1 < args.size() and args[bi + 1].is_valid_float() else (90.0 if bi >= 0 else 0.0)})
	else:
		goto("menu")


func _ui_shots() -> void:
	var dir := ProjectSettings.globalize_path("res://").path_join("shots")
	DirAccess.make_dir_recursive_absolute(dir)
	await get_tree().create_timer(1.5).timeout
	var demo := find_demo()
	for s in [["menu", {}], ["select", {}], ["info", {"entry": demo}], ["settings", {}], ["icons", {}]]:
		_swap(s[0], s[1])
		await get_tree().create_timer(1.6).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(dir.path_join("ui_%s.png" % s[0]))
	if current:
		current.queue_free()
	var gs: Node = load("res://scripts/game/game_scene.gd").new()
	gs.set("params", {"entry": demo, "auto": true})
	root.add_child(gs)
	current = gs
	await get_tree().create_timer(4.0).timeout
	gs.call("_pause")
	await get_tree().create_timer(1.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir.path_join("ui_pause.png"))
	get_tree().quit()


# ------------------------------------------------------------ scenes

func goto(name: String, params: Dictionary = {}) -> void:
	var tw := create_tween()
	if current != null:
		tw.tween_property(_fade, "color:a", 1.0, 0.14)
	tw.tween_callback(func(): _swap(name, params))
	tw.tween_property(_fade, "color:a", 0.0, 0.22)


func _swap(name: String, params: Dictionary) -> void:
	if current != null:
		current.queue_free()
		current = null
	var scr: Script
	match name:
		"menu":
			scr = load("res://scripts/ui/main_menu.gd")
		"select":
			scr = load("res://scripts/ui/song_select.gd")
		"info":
			scr = load("res://scripts/ui/level_info.gd")
		"settings":
			scr = load("res://scripts/ui/settings_menu.gd")
		"icons":
			scr = load("res://scripts/ui/icon_kit.gd")
		"game":
			scr = load("res://scripts/game/game_scene.gd")
	var n: Node = scr.new()
	n.set("params", params)
	current = n
	root.add_child(n)


func quit() -> void:
	_stop_scan()
	_stop_pregen()
	save_settings()
	get_tree().quit()


# ------------------------------------------------------------ settings / progress

func p1() -> Color:
	return GDC.PALETTE[clampi(int(settings["p1"]), 0, GDC.PALETTE.size() - 1)]


func p2() -> Color:
	return GDC.PALETTE[clampi(int(settings["p2"]), 0, GDC.PALETTE.size() - 1)]


func tolerance() -> float:
	return [0.03, 0.045, 0.06][clampi(int(settings["leniency"]), 0, 2)]


func _load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(SETTINGS_FILE) == OK:
		for k in settings.keys():
			if cf.has_section_key("s", k):
				settings[k] = cf.get_value("s", k)


func save_settings() -> void:
	var cf := ConfigFile.new()
	for k in settings.keys():
		cf.set_value("s", k, settings[k])
	cf.save(SETTINGS_FILE)
	_apply_audio_volumes()


func _apply_display() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if settings["vsync"] else DisplayServer.VSYNC_DISABLED)
	if settings["fullscreen"]:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	# GD-style Low Detail Mode for weak PCs: no particles / glow / deco, no MSAA
	GDDraw.low_detail = bool(settings["low_detail"])
	get_viewport().msaa_2d = Viewport.MSAA_DISABLED if GDDraw.low_detail else Viewport.MSAA_2X


func apply_settings() -> void:
	_apply_display()
	save_settings()


func _load_progress() -> void:
	if FileAccess.file_exists(PROGRESS_FILE):
		var d = JSON.parse_string(FileAccess.get_file_as_string(PROGRESS_FILE))
		if d is Dictionary:
			progress = d


func save_progress() -> void:
	var f := FileAccess.open(PROGRESS_FILE, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(progress))


func get_progress(path: String) -> Dictionary:
	if not progress.has(path):
		progress[path] = {"best": 0.0, "practice": 0.0, "attempts": 0, "jumps": 0, "acc": 0.0, "grade": "", "done": false}
	return progress[path]


# ------------------------------------------------------------ audio

func _setup_audio() -> void:
	for bus_name in ["Music", "SFX"]:
		if AudioServer.get_bus_index(bus_name) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, bus_name)
			AudioServer.set_bus_send(AudioServer.bus_count - 1, "Master")
	_apply_audio_volumes()
	menu_music = AudioStreamPlayer.new()
	menu_music.bus = "Music"
	add_child(menu_music)
	for i in 6:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_sfx_players.append(p)
	_sfx["click"] = Sfx.click()
	_sfx["explode"] = Sfx.explode()
	_sfx["complete"] = Sfx.complete()
	_sfx["checkpoint"] = Sfx.checkpoint()
	_sfx["hit"] = Sfx.hit()


func _apply_audio_volumes() -> void:
	var mi := AudioServer.get_bus_index("Music")
	var si := AudioServer.get_bus_index("SFX")
	if mi >= 0:
		AudioServer.set_bus_volume_db(mi, linear_to_db(maxf(float(settings["music_volume"]), 0.0001)))
	if si >= 0:
		AudioServer.set_bus_volume_db(si, linear_to_db(maxf(float(settings["sfx_volume"]), 0.0001)))


func sfx(name: String, pitch: float = 1.0) -> void:
	if not _sfx.has(name):
		return
	for p in _sfx_players:
		if not p.playing:
			p.stream = _sfx[name]
			p.pitch_scale = pitch
			p.play()
			return
	var p0: AudioStreamPlayer = _sfx_players[0]
	p0.stream = _sfx[name]
	p0.play()


func load_audio(path: String) -> AudioStream:
	if not FileAccess.file_exists(path):
		path = _find_case_insensitive(path)
		if path == "":
			return null
	var ext := path.get_extension().to_lower()
	match ext:
		"mp3":
			var s := AudioStreamMP3.new()
			s.data = FileAccess.get_file_as_bytes(path)
			return s
		"ogg":
			return AudioStreamOggVorbis.load_from_file(path)
		"wav":
			return AudioStreamWAV.load_from_file(path)
	# unknown extension: sniff
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() > 4 and bytes[0] == 0x4F and bytes[1] == 0x67:
		return AudioStreamOggVorbis.load_from_buffer(bytes)
	var s2 := AudioStreamMP3.new()
	s2.data = bytes
	return s2


func _find_case_insensitive(path: String) -> String:
	var dir := path.get_base_dir()
	var fname := path.get_file().to_lower()
	var d := DirAccess.open(dir)
	if d == null:
		return ""
	for f in d.get_files():
		if f.to_lower() == fname:
			return dir.path_join(f)
	return ""


func play_menu_music(entry: Dictionary, fade := true) -> void:
	if entry.is_empty():
		return
	var path := entry_audio(entry)
	if path == menu_music_path and menu_music.playing:
		return
	var st := load_audio(path)
	if st == null:
		return
	menu_music_path = path
	menu_music.stream = st
	var pv: float = entry.get("preview", -1)
	var start := pv / 1000.0 if pv >= 0 else float(entry.get("length", 60.0)) * 0.4
	menu_music.volume_db = -30.0 if fade else 0.0
	menu_music.play(maxf(start, 0.0))
	if fade:
		create_tween().tween_property(menu_music, "volume_db", 0.0, 0.8)


func stop_menu_music() -> void:
	menu_music.stop()
	menu_music_path = ""


# ------------------------------------------------------------ library

func find_demo() -> Dictionary:
	for e in library:
		if String(e["path"]).contains("osudash_demo"):
			return e
	var p := DemoMap.ensure(ProjectSettings.globalize_path(SONGS_DIR.path_join("osudash_demo")))
	var bm := OsuParser.parse_file(p)
	return make_entry(bm) if bm else {}


static func make_entry(bm: OsuBeatmap) -> Dictionary:
	return decorate({
		"path": bm.path, "folder": bm.folder, "title": bm.title, "artist": bm.artist,
		"creator": bm.creator, "version": bm.version, "audio": bm.audio_path(), "bg": bm.bg_path(),
		"length": bm.length_s(), "bpm": bm.main_bpm(), "objects": bm.objects.size(),
		"stars": bm.estimate_stars(), "preview": bm.preview_time, "mode": bm.mode, "od": bm.od,
		"mtime": FileAccess.get_modified_time(bm.path), "v": LIB_VERSION,
	})


## Absolute audio path of a library entry (stored relative to the map folder).
static func entry_audio(e: Dictionary) -> String:
	var au := String(e.get("audio", ""))
	if au == "" or au.is_absolute_path():
		return au
	return String(e["path"]).get_base_dir().path_join(au)


## Normalises a library entry and keeps it compact: 100k+ of them live in
## memory and Godot strings are UTF-32, so the folder is derived from the path,
## audio is stored relative, and keys are the shared literals below (entries
## parsed from JSON would otherwise carry their own copy of every key string).
static func decorate(e: Dictionary) -> Dictionary:
	var path := String(e["path"])
	var dir := path.get_base_dir() + "/"
	var au := String(e.get("audio", ""))
	if au.begins_with(dir):
		au = au.substr(dir.length())
	return {
		"path": path, "title": e.get("title", ""), "artist": e.get("artist", ""),
		"creator": e.get("creator", ""), "version": e.get("version", ""), "audio": au,
		"length": e.get("length", 0.0), "bpm": e.get("bpm", 0.0), "objects": e.get("objects", 0),
		"stars": e.get("stars", 0.0), "preview": e.get("preview", -1), "mode": e.get("mode", 0),
		"od": e.get("od", 5.0), "mtime": e.get("mtime", 0), "v": e.get("v", 0),
	}


## Sort key: artist, title, difficulty (path hash keeps it unique).
static func sort_key(e: Dictionary) -> String:
	return "%s%s%06.2f%08x" % [String(e["artist"]).to_lower(), String(e["title"]).to_lower(),
		float(e["stars"]), String(e["path"]).hash()]


## True when every word of the (lowercase) query occurs in some text field.
static func matches(e: Dictionary, words: PackedStringArray) -> bool:
	for w in words:
		if String(e["title"]).findn(w) < 0 and String(e["artist"]).findn(w) < 0 				and String(e["creator"]).findn(w) < 0 and String(e["version"]).findn(w) < 0:
			return false
	return true


static func _sorted(entries: Array) -> Array:
	# native string sort on temporary keys (fast for 100k+ maps)
	var keys := PackedStringArray()
	var by_key := {}
	for e in entries:
		var k := sort_key(e)
		keys.append(k)
		by_key[k] = e
	keys.sort()
	var out: Array = []
	out.resize(keys.size())
	var n := 0
	for i in keys.size():
		if i > 0 and keys[i] == keys[i - 1]:
			continue
		out[n] = by_key[keys[i]]
		n += 1
	out.resize(n)
	return out


## Writes the library cache as a JSON array with one entry per line, so both
## writing and reading stream entry by entry (no 250 MB intermediate string).
static func _write_cache(entries: Array) -> void:
	var f := FileAccess.open(LIB_FILE + ".tmp", FileAccess.WRITE)
	if f:
		f.store_line("[")
		var n := entries.size()
		for i in n:
			f.store_line(JSON.stringify(entries[i]) + ("," if i < n - 1 else ""))
		f.store_line("]")
		f.close()
		DirAccess.rename_absolute(ProjectSettings.globalize_path(LIB_FILE + ".tmp"), ProjectSettings.globalize_path(LIB_FILE))


func _insert_sorted(e: Dictionary) -> void:
	if _lib_paths.has(e["path"]):
		return
	_lib_paths[e["path"]] = true
	var i := library.bsearch_custom(sort_key(e), func(x, k): return sort_key(x) < k)
	library.insert(i, e)


func rescan(load_cache: bool = false) -> void:
	if scanning:
		_rescan_pending = true
		return
	scanning = true
	_scan_abort = false
	scan_status.emit("Loading library..." if load_cache else "Scanning songs...")
	var roots: Array = [ProjectSettings.globalize_path(SONGS_DIR)]
	for f in settings["folders"]:
		roots.append(f)
	var cache := {}
	for e in library:
		cache[e["path"]] = e
	_scan_thread = Thread.new()
	_scan_thread.start(_scan_worker.bind(roots, cache, load_cache))


## Background scan: finds beatmap folders, parses them in parallel chunks on
## the worker pool and streams new maps to the main thread as it goes, so the
## list fills up (and is playable) long before the scan finishes.
static func _read_cache() -> Array:
	var out: Array = []
	var f := FileAccess.open(LIB_FILE, FileAccess.READ)
	if f == null:
		return out
	while not f.eof_reached():
		var line := f.get_line()
		if line.length() > 200000:
			# old single-line format
			var d = JSON.parse_string(line)
			if not (d is Array):
				return []
			for e in d:
				out.append(decorate(e))
			return out
		line = line.strip_edges()
		if line == "[" or line == "]" or line == "":
			continue
		if line.ends_with(","):
			line = line.substr(0, line.length() - 1)
		var e = JSON.parse_string(line)
		if e is Dictionary and e.has("path"):
			out.append(decorate(e))
	return out


func _scan_worker(roots: Array, cache: Dictionary, load_cache: bool) -> void:
	if load_cache and FileAccess.file_exists(LIB_FILE):
		var d = _read_cache()
		if d is Array:
			var sorted0 := _sorted(d)
			var paths0 := {}
			for e in sorted0:
				cache[e["path"]] = e
				paths0[e["path"]] = true
			call_deferred("_cache_ready", sorted0, paths0)
	var folders: Array = []
	for r in roots:
		_collect_dirs(r, 0, folders)
		if _scan_abort:
			return
	var result: Array = []
	var mutex := Mutex.new()
	var fresh: Array = []          # parsed this chunk (not from cache)
	var fresh_total := 0
	var since_save := 0
	var chunk := 256
	var i0 := 0
	# use half the cores so the menus stay smooth while scanning
	var workers := maxi(1, OS.get_processor_count() / 2)
	while i0 < folders.size() and not _scan_abort:
		while scan_paused and not _scan_abort:
			OS.delay_msec(50)
		var part := folders.slice(i0, mini(i0 + chunk, folders.size()))
		var gid := WorkerThreadPool.add_group_task(_scan_folder.bind(part, cache, result, fresh, mutex), part.size(), workers)
		WorkerThreadPool.wait_for_group_task_completion(gid)
		i0 += part.size()
		mutex.lock()
		var batch := fresh.duplicate()
		fresh.clear()
		var found := result.size()
		mutex.unlock()
		fresh_total += batch.size()
		since_save += batch.size()
		call_deferred("_scan_batch", batch, "Scanning songs... %d maps  (%d%%)" % [found, int(100.0 * i0 / maxf(folders.size(), 1.0))])
		if since_save >= 4000:
			since_save = 0
			# keep progress on disk: everything known so far + untouched cache entries
			var merged := cache.duplicate()
			mutex.lock()
			for e in result:
				merged[e["path"]] = e
			mutex.unlock()
			_write_cache(merged.values())
	if _scan_abort:
		var merged2 := cache.duplicate()
		for e in result:
			merged2[e["path"]] = e
		_write_cache(merged2.values())
		return
	var sorted := _sorted(result)
	_write_cache(sorted)
	var paths := {}
	for e in sorted:
		paths[e["path"]] = true
	call_deferred("_scan_done", sorted, paths)


func _scan_folder(idx: int, part: Array, cache: Dictionary, result: Array, fresh: Array, mutex: Mutex) -> void:
	if _scan_abort:
		return
	var dir: String = part[idx]
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		if f.get_extension().to_lower() != "osu":
			continue
		var p := dir.path_join(f)
		var mt := FileAccess.get_modified_time(p)
		var c = cache.get(p)
		if c != null and int(c.get("mtime", -1)) == mt and int(c.get("v", 0)) == LIB_VERSION:
			mutex.lock()
			result.append(c)
			mutex.unlock()
			continue
		var e := OsuParser.parse_light_entry(p)
		if e.is_empty():
			continue
		e["mtime"] = mt
		e["v"] = LIB_VERSION
		e = decorate(e)
		mutex.lock()
		result.append(e)
		fresh.append(e)
		mutex.unlock()


func _collect_dirs(dir: String, depth: int, out: Array) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	out.append(dir)
	if depth < 2:
		for sub in d.get_directories():
			if _scan_abort:
				return
			_collect_dirs(dir.path_join(sub), depth + 1, out)


## Main thread: swap in the cached library (the path index is built on the
## scan thread; doing it here stalled a frame for ~50 ms with 100k+ maps).
func _cache_ready(entries: Array, paths: Dictionary) -> void:
	# keep anything inserted meanwhile (demo / fresh imports)
	var extra: Array = []
	for e in library:
		extra.append(e)
	library = entries
	_lib_paths = paths
	for e in extra:
		_insert_sorted(e)
	scan_status.emit("Scanning songs...")
	library_changed.emit()


func _scan_report(text: String) -> void:
	scan_status.emit(text)


func _scan_batch(batch: Array, status: String) -> void:
	for e in batch:
		_insert_sorted(e)
	scan_status.emit(status)
	if not batch.is_empty():
		var now := Time.get_ticks_msec()
		if now - _last_lib_emit > 1200:
			_last_lib_emit = now
			library_changed.emit()


func _scan_done(result: Array, paths: Dictionary) -> void:
	if _scan_thread:
		_scan_thread.wait_to_finish()
		_scan_thread = null
	library = result
	_lib_paths = paths
	scanning = false
	scan_status.emit("")
	library_changed.emit()
	if _rescan_pending:
		_rescan_pending = false
		rescan()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		_stop_scan()
		_stop_pregen()


func _stop_pregen() -> void:
	_pregen_next = []
	if pregen_gen:
		pregen_gen.abort = true
	if _pregen_thread and _pregen_thread.is_started():
		_pregen_thread.wait_to_finish()
		_pregen_thread = null


func _stop_scan() -> void:
	_scan_abort = true
	if _scan_thread and _scan_thread.is_started():
		_scan_thread.wait_to_finish()
		_scan_thread = null


func _on_files_dropped(files: PackedStringArray) -> void:
	import_paths(files)


func import_paths(paths: PackedStringArray) -> void:
	var changed := false
	for p in paths:
		var ext := p.get_extension().to_lower()
		if ext == "osz" or ext == "zip":
			if _extract_osz(p):
				changed = true
		elif ext == "osu":
			var folder := p.get_base_dir()
			if not settings["folders"].has(folder):
				settings["folders"].append(folder)
			changed = true
		elif DirAccess.dir_exists_absolute(p):
			if not settings["folders"].has(p):
				settings["folders"].append(p)
			changed = true
	if changed:
		save_settings()
		rescan()


func _extract_osz(path: String) -> bool:
	var zr := ZIPReader.new()
	if zr.open(path) != OK:
		return false
	var name := path.get_file().get_basename().validate_filename()
	var dest := ProjectSettings.globalize_path(SONGS_DIR.path_join(name))
	DirAccess.make_dir_recursive_absolute(dest)
	for f in zr.get_files():
		if f.ends_with("/"):
			continue
		if SKIP_EXT.has(f.get_extension().to_lower()):
			continue
		var out := dest.path_join(f)
		DirAccess.make_dir_recursive_absolute(out.get_base_dir())
		var fa := FileAccess.open(out, FileAccess.WRITE)
		if fa:
			fa.store_buffer(zr.read_file(f))
			fa.close()
	zr.close()
	return true


# ------------------------------------------------------------ level cache

# ------------------------------------------------------------ background level build

signal pregen_finished(key: String)
var pregen_key := ""
var pregen_gen: LevelGenerator
var _pregen_thread: Thread
var _pregen_next: Array = []


## Starts building the level for a map in the background (level page), so
## pressing Play is instant. Results land in level_cache and on disk.
func pregen(entry: Dictionary, seed_v: int) -> void:
	if entry.is_empty():
		return
	var key := cache_key(entry, seed_v)
	if level_cache.has(key) or pregen_key == key:
		return
	if _pregen_thread:
		_pregen_next = [entry, seed_v]
		return
	pregen_key = key
	pregen_gen = LevelGenerator.new()
	_pregen_thread = Thread.new()
	_pregen_thread.start(_pregen_worker.bind(key, String(entry["path"]), tolerance(), seed_v, pregen_gen))


func _pregen_worker(key: String, path: String, tol: float, seed_v: int, g: LevelGenerator) -> void:
	var r := LevelGenerator.load_or_generate(path, tol, seed_v, g)
	call_deferred("_pregen_done", key, r)


func _pregen_done(key: String, r: Array) -> void:
	if _pregen_thread:
		_pregen_thread.wait_to_finish()
		_pregen_thread = null
	if r[0] != null and r[1] != null:
		if level_cache.size() > 6:
			level_cache.clear()
		level_cache[key] = r
		for line in r[1].gen_log:
			print(line)
	pregen_key = ""
	pregen_finished.emit(key)
	if not _pregen_next.is_empty():
		var nx := _pregen_next
		_pregen_next = []
		pregen(nx[0], nx[1])


func cache_key(entry: Dictionary, seed_v: int) -> String:
	return "%s|%.3f|%d" % [entry["path"], tolerance(), seed_v]
