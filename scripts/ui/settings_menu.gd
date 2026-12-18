extends Control
## GD style options screen.

var params := {}
var bg: GDBackground
var folders_label: Label
var offset_label: Label


func _ready() -> void:
	GDUI.full_rect(self)
	bg = GDBackground.new()
	add_child(bg)
	var back := GDButton.make("circle", Color8(60, 200, 40), "back")
	GDUI.place(back, Vector2(0, 0), Vector2(56, 52), Vector2(84, 84))
	back.pressed.connect(_back)
	add_child(back)
	var title := GDUI.gold_label("Options", 54)
	GDUI.place(title, Vector2(0.5, 0), Vector2(0, 50), Vector2(600, 70))
	add_child(title)
	var panel := GDUI.panel(GDUI.brown_style(24))
	GDUI.place(panel, Vector2(0.5, 0.5), Vector2(0, 40), Vector2(1060, 560))
	add_child(panel)
	# left column: sliders
	var y := -200.0
	_slider("Music volume", "music_volume", 0.0, 1.0, 0.0, Vector2(-270, y))
	_slider("SFX volume", "sfx_volume", 0.0, 1.0, 0.0, Vector2(-270, y + 80))
	offset_label = _slider("Audio offset", "offset_ms", -200.0, 200.0, 1.0, Vector2(-270, y + 160))
	_update_offset()
	var len_l := GDUI.label("Timing leniency (level generation)", 20)
	GDUI.place(len_l, Vector2(0.5, 0.5), Vector2(-270, y + 245), Vector2(480, 30))
	add_child(len_l)
	var names := ["Strict", "Normal", "Lenient"]
	var btns: Array = []
	for i in 3:
		var b := GDButton.make("rect", Color8(60, 200, 40) if int(Game.settings["leniency"]) == i else Color8(110, 110, 110), "", names[i])
		b.font_size = 20
		GDUI.place(b, Vector2(0.5, 0.5), Vector2(-420 + i * 150, y + 290), Vector2(140, 50))
		btns.append(b)
		add_child(b)
	for i in 3:
		var bi: GDButton = btns[i]
		bi.pressed.connect(func():
			Game.settings["leniency"] = i
			Game.level_cache.clear()
			Game.save_settings()
			for j in 3:
				btns[j].color = Color8(60, 200, 40) if j == i else Color8(110, 110, 110)
				btns[j].queue_redraw())
	# songs folders
	var fl := GDUI.label("osu! song folders", 20)
	GDUI.place(fl, Vector2(0.5, 0.5), Vector2(-270, y + 360), Vector2(480, 30))
	add_child(fl)
	folders_label = GDUI.label("", 14, Color(1, 1, 1, 0.85))
	folders_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	GDUI.place(folders_label, Vector2(0.5, 0.5), Vector2(-270, y + 410), Vector2(480, 60))
	add_child(folders_label)
	var addf := GDButton.make("rect", Color8(40, 170, 255), "", "Add folder")
	addf.font_size = 18
	GDUI.place(addf, Vector2(0.5, 0.5), Vector2(-370, y + 470), Vector2(180, 46))
	addf.pressed.connect(_add_folder)
	add_child(addf)
	var clr := GDButton.make("rect", Color8(200, 60, 60), "", "Clear")
	clr.font_size = 18
	GDUI.place(clr, Vector2(0.5, 0.5), Vector2(-190, y + 470), Vector2(140, 46))
	clr.pressed.connect(func():
		Game.settings["folders"] = []
		Game.save_settings()
		Game.rescan()
		_update_folders())
	add_child(clr)
	_update_folders()
	# right column: toggles
	var toggles := [
		["Show percentage", "show_percent"],
		["Show judgements (300/100/50)", "show_judgements"],
		["Show hit error bar", "show_error_bar"],
		["Hitsounds on press", "hitsounds"],
		["Note markers (osu! circles)", "note_markers"],
		["osu! HP: misses can kill", "hp_fail"],
		["Low detail mode (weak PCs)", "low_detail"],
		["Fullscreen", "fullscreen"],
		["VSync", "vsync"],
	]
	for i in toggles.size():
		var tg: Array = toggles[i]
		var cb := GDButton.make("check", Color.WHITE)
		cb.toggled_on = bool(Game.settings[tg[1]])
		GDUI.place(cb, Vector2(0.5, 0.5), Vector2(110, y - 10 + i * 56), Vector2(46, 46))
		var key: String = tg[1]
		cb.pressed.connect(func():
			cb.toggled_on = not cb.toggled_on
			Game.settings[key] = cb.toggled_on
			Game.apply_settings()
			cb.queue_redraw())
		add_child(cb)
		var l := GDUI.label(tg[0], 20, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
		GDUI.place(l, Vector2(0.5, 0.5), Vector2(320, y - 10 + i * 56), Vector2(360, 40))
		add_child(l)
	var info := GDUI.label("Data folder: " + ProjectSettings.globalize_path("user://"), 13, Color(1, 1, 1, 0.6))
	GDUI.place(info, Vector2(0.5, 1), Vector2(0, -22), Vector2(1100, 24))
	add_child(info)


func _slider(text: String, key: String, mn: float, mx: float, step: float, pos: Vector2) -> Label:
	var l := GDUI.label(text, 20)
	GDUI.place(l, Vector2(0.5, 0.5), pos + Vector2(0, -24), Vector2(480, 30))
	add_child(l)
	var s := GDSlider.new()
	s.min_value = mn
	s.max_value = mx
	s.step = step
	s.value = float(Game.settings[key])
	GDUI.place(s, Vector2(0.5, 0.5), pos + Vector2(0, 14), Vector2(380, 40))
	s.changed.connect(func(v):
		Game.settings[key] = int(v) if step >= 1.0 else v
		if key == "offset_ms":
			_update_offset()
		Game.save_settings())
	add_child(s)
	return l


func _update_offset() -> void:
	if offset_label:
		offset_label.text = "Audio offset: %d ms" % int(Game.settings["offset_ms"])


func _update_folders() -> void:
	var f: Array = Game.settings["folders"]
	folders_label.text = "(none — drop folders on the window)" if f.is_empty() else "\n".join(PackedStringArray(f))


func _add_folder() -> void:
	var fd := FileDialog.new()
	fd.use_native_dialog = true
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	fd.title = "Select osu! Songs folder"
	fd.dir_selected.connect(func(d):
		Game.import_paths(PackedStringArray([d]))
		_update_folders())
	add_child(fd)
	fd.popup_centered(Vector2i(900, 600))


func _back() -> void:
	Game.save_settings()
	Game.goto("menu")


func _process(d: float) -> void:
	var vs := get_viewport_rect().size
	bg.view_size = vs
	bg.cam_x += d * 50.0
	bg.ground_y = 1.0e9


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_ESCAPE:
		_back()
