extends Control
## Beatmap list in the style of Geometry Dash's online level browser.

var params := {}
var bg: GDBackground
var list: SongList
var search: LineEdit
var _search_timer: Timer
var _last_q := ""
var _last_lib := -1
var status: Label
var count_label: Label


func _ready() -> void:
	GDUI.full_rect(self)
	bg = GDBackground.new()
	add_child(bg)
	var title := GDUI.gold_label("osu! Beatmaps", 50)
	GDUI.place(title, Vector2(0.5, 0), Vector2(0, 42), Vector2(700, 64))
	add_child(title)
	var back := GDButton.make("circle", Color8(60, 200, 40), "back")
	GDUI.place(back, Vector2(0, 0), Vector2(56, 52), Vector2(84, 84))
	back.pressed.connect(func(): Game.goto("menu"))
	add_child(back)
	var panel := GDUI.panel(GDUI.brown_style(24))
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -500
	panel.offset_right = 500
	panel.offset_top = 132
	panel.offset_bottom = -54
	add_child(panel)
	list = SongList.new()
	list.anchor_right = 1.0
	list.anchor_bottom = 1.0
	list.offset_left = 10
	list.offset_top = 10
	list.offset_right = -10
	list.offset_bottom = -10
	list.clip_contents = true
	panel.add_child(list)
	list.view_requested.connect(_on_view)
	list.selected.connect(_on_selected)
	search = LineEdit.new()
	search.placeholder_text = "Search title / artist / mapper..."
	search.text = Game.search_text
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.45)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	search.add_theme_stylebox_override("normal", sb)
	search.add_theme_stylebox_override("focus", sb)
	search.add_theme_font_override("font", GDUI.font())
	search.add_theme_font_size_override("font_size", 22)
	search.add_theme_color_override("font_color", Color.WHITE)
	GDUI.place(search, Vector2(0.5, 0), Vector2(0, 104), Vector2(560, 42))
	search.text_changed.connect(func(tx):
		Game.search_text = tx
		# debounce: filtering 100k+ maps on every keystroke stutters on slow PCs
		_search_timer.start(0.15))
	_search_timer = Timer.new()
	_search_timer.one_shot = true
	_search_timer.timeout.connect(_refilter)
	add_child(_search_timer)
	add_child(search)
	var side := [["folder", Color8(40, 190, 255), "Import", _import],
		["refresh", Color8(60, 200, 40), "Rescan", func(): Game.rescan()],
		["dice", Color8(255, 160, 40), "Random", _random]]
	for i in side.size():
		var s: Array = side[i]
		var b := GDButton.make("circle", s[1], s[0])
		GDUI.place(b, Vector2(1, 0.5), Vector2(-70, -150 + i * 130), Vector2(90, 90))
		b.pressed.connect(s[3])
		add_child(b)
		var lb := GDUI.label(s[2], 18)
		GDUI.place(lb, Vector2(1, 0.5), Vector2(-70, -90 + i * 130), Vector2(140, 26))
		add_child(lb)
	status = GDUI.label("", 18, Color(1, 1, 1, 0.85))
	GDUI.place(status, Vector2(0.5, 1), Vector2(0, -26), Vector2(800, 30))
	add_child(status)
	Game.library_changed.connect(_refilter)
	Game.scan_status.connect(_on_scan_status)
	_refilter()


func _on_view(e: Dictionary) -> void:
	Game.last_selected = e["path"]
	Game.goto("info", {"entry": e})


func _on_selected(e: Dictionary) -> void:
	Game.last_selected = e["path"]
	Game.play_menu_music(e)


func _on_scan_status(s: String) -> void:
	if s != "":
		status.text = s
	elif is_inside_tree():
		status.text = "%d / %d beatmaps" % [list.items.size(), Game.library.size()]


func _refilter() -> void:
	if not is_inside_tree():
		return
	var q := search.text.strip_edges().to_lower()
	var words := q.split(" ", false)
	var res: Array = []
	# typing more letters only narrows the previous results
	var src: Array = Game.library
	if _last_q != "" and q.begins_with(_last_q) and _last_lib == Game.library.size():
		src = list.items
	_last_q = q
	_last_lib = Game.library.size()
	if words.is_empty():
		res = Game.library.duplicate()
	else:
		for e in src:
			if Game.matches(e, words):
				res.append(e)
	var first := list.items.is_empty()
	list.set_items(res)
	if first:
		list.select_path(Game.last_selected)
	if not Game.scanning:
		status.text = "%d / %d beatmaps" % [res.size(), Game.library.size()]


func _random() -> void:
	if list.items.is_empty():
		return
	var e: Dictionary = list.items[randi() % list.items.size()]
	list.select_path(e["path"])
	Game.last_selected = e["path"]
	Game.play_menu_music(e)


func _import() -> void:
	var fd := FileDialog.new()
	fd.use_native_dialog = true
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	fd.filters = PackedStringArray(["*.osz, *.osu, *.zip ; osu! beatmaps"])
	fd.title = "Import osu! beatmaps"
	fd.files_selected.connect(func(paths): Game.import_paths(paths))
	add_child(fd)
	fd.popup_centered(Vector2i(900, 600))


func _process(_d: float) -> void:
	var vs := get_viewport_rect().size
	bg.view_size = vs
	bg.cam_x += _d * 60.0
	bg.ground_y = 1.0e9


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_ESCAPE:
			Game.goto("menu")
		elif e.keycode == KEY_ENTER and list.sel >= 0:
			Game.goto("info", {"entry": list.items[list.sel]})
		elif e.keycode == KEY_DOWN:
			list.move_sel(1)
		elif e.keycode == KEY_UP:
			list.move_sel(-1)


class SongList extends Control:
	signal view_requested(entry)
	signal selected(entry)
	const ROW := 104.0
	var items: Array = []
	var scroll := 0.0
	var target := 0.0
	var sel := -1
	var _drag_y := -1.0
	var _drag_moved := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func set_items(a: Array) -> void:
		var keep := ""
		if sel >= 0 and sel < items.size():
			keep = items[sel]["path"]
		var top_path := ""
		var top_i := int(scroll / ROW)
		if top_i >= 0 and top_i < items.size():
			top_path = items[top_i]["path"]
		var frac := scroll - top_i * ROW
		items = a
		sel = -1
		if keep != "" or top_path != "":
			for i in items.size():
				var p: String = items[i]["path"]
				if p == keep:
					sel = i
				if p == top_path:
					scroll = i * ROW + frac
					target = scroll
		target = clampf(target, 0.0, _max_scroll())
		scroll = clampf(scroll, 0.0, _max_scroll())
		queue_redraw()

	func select_path(p: String) -> void:
		for i in items.size():
			if items[i]["path"] == p:
				sel = i
				target = clampf(i * ROW - size.y * 0.5 + ROW * 0.5, 0.0, _max_scroll())
				scroll = target
				break
		queue_redraw()

	func move_sel(d: int) -> void:
		if items.is_empty():
			return
		sel = clampi(sel + d, 0, items.size() - 1)
		target = clampf(sel * ROW - size.y * 0.5 + ROW * 0.5, 0.0, _max_scroll())
		selected.emit(items[sel])
		queue_redraw()

	func _max_scroll() -> float:
		return maxf(0.0, items.size() * ROW - size.y)

	func _process(delta: float) -> void:
		if absf(scroll - target) > 0.5:
			scroll = lerpf(scroll, target, minf(1.0, delta * 14.0))
			queue_redraw()

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton:
			if e.button_index == MOUSE_BUTTON_WHEEL_DOWN and e.pressed:
				target = clampf(target + ROW * 1.5, 0.0, _max_scroll())
				accept_event()
			elif e.button_index == MOUSE_BUTTON_WHEEL_UP and e.pressed:
				target = clampf(target - ROW * 1.5, 0.0, _max_scroll())
				accept_event()
			elif e.button_index == MOUSE_BUTTON_LEFT:
				if e.pressed:
					_drag_y = e.position.y
					_drag_moved = false
				else:
					if not _drag_moved:
						_click(e.position)
					_drag_y = -1.0
				accept_event()
		elif e is InputEventMouseMotion and _drag_y >= 0.0:
			var dy: float = e.position.y - _drag_y
			if absf(dy) > 6.0:
				_drag_moved = true
			if _drag_moved:
				target = clampf(target - e.relative.y, 0.0, _max_scroll())
				scroll = target
				queue_redraw()

	func _click(p: Vector2) -> void:
		var i := int((p.y + scroll) / ROW)
		if i < 0 or i >= items.size():
			return
		var view_rect := Rect2(size.x - 170, i * ROW - scroll + 24, 150, 56)
		if view_rect.has_point(p) or i == sel:
			Game.sfx("click")
			view_requested.emit(items[i])
			return
		sel = i
		selected.emit(items[i])
		queue_redraw()

	func _draw() -> void:
		var f := GDUI.font()
		if items.is_empty():
			GDDraw.text_outline(self, f, Vector2(0, size.y * 0.5), "No beatmaps. Import .osz files!", 28, Color.WHITE,
				HORIZONTAL_ALIGNMENT_CENTER, size.x)
			return
		var i0 := maxi(int(scroll / ROW), 0)
		var i1 := mini(int((scroll + size.y) / ROW) + 1, items.size() - 1)
		for i in range(i0, i1 + 1):
			var e: Dictionary = items[i]
			var y := i * ROW - scroll
			var r := Rect2(0, y, size.x, ROW)
			var col := Color8(161, 84, 40) if i % 2 == 0 else Color8(194, 112, 60)
			if i == sel:
				col = col.lightened(0.15)
			draw_rect(r, col)
			draw_line(Vector2(0, y + ROW - 1), Vector2(size.x, y + ROW - 1), Color(0, 0, 0, 0.25), 2.0)
			var stars: float = e.get("stars", 1.0)
			GDDraw.draw_face(self, Vector2(56, y + ROW * 0.5 - 6), 30.0, OsuBeatmap.face_for(stars))
			GDDraw.text_outline(self, f, Vector2(4, y + ROW - 10), "%.1f*" % stars, 16, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 104)
			var title := "%s" % e["title"]
			GDDraw.text_outline(self, f, Vector2(112, y + 40), title, 28, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, size.x - 300)
			GDDraw.text_outline(self, f, Vector2(112, y + 66), "By %s" % e["creator"], 18, Color8(255, 210, 70), HORIZONTAL_ALIGNMENT_LEFT, 300)
			GDDraw.text_outline(self, f, Vector2(112, y + 92), "%s  [%s]" % [e["artist"], e["version"]], 16, Color(1, 1, 1, 0.92),
				HORIZONTAL_ALIGNMENT_LEFT, size.x - 310)
			var info := "%s   %d BPM   %d obj" % [GDUI.fmt_time(e.get("length", 0.0)), int(e.get("bpm", 0)), int(e.get("objects", 0))]
			GDDraw.text_outline(self, f, Vector2(420, y + 66), info, 16, Color(1, 1, 1, 0.85), HORIZONTAL_ALIGNMENT_LEFT, size.x - 600)
			var pr: Dictionary = Game.progress.get(e["path"], {})
			if pr.get("done", false):
				GDDraw.text_outline(self, f, Vector2(size.x - 300, y + 66), "%s  %.1f%%" % [pr.get("grade", ""), float(pr.get("acc", 0)) * 100.0], 18,
					Color8(120, 255, 80), HORIZONTAL_ALIGNMENT_RIGHT, 120)
			elif float(pr.get("best", 0.0)) > 0.0:
				GDDraw.text_outline(self, f, Vector2(size.x - 300, y + 66), "%d%%" % int(float(pr["best"]) * 100.0), 18,
					Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 120)
			# View button
			var br := Rect2(size.x - 170, y + 24, 150, 56)
			draw_colored_polygon(GDDraw.rrect_pts(br, 14), Color.BLACK)
			GDDraw.grad_poly(self, GDDraw.rrect_pts(br.grow(-4), 11), Color8(140, 240, 70), Color8(60, 170, 20))
			GDDraw.text_outline(self, f, Vector2(br.position.x, br.position.y + 38), "View", 24, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, br.size.x)
		# scrollbar
		var ms := _max_scroll()
		if ms > 0.0:
			var h := maxf(40.0, size.y * size.y / (items.size() * ROW))
			var yy := (size.y - h) * scroll / ms
			draw_rect(Rect2(size.x - 6, yy, 5, h), Color(0, 0, 0, 0.4))
