extends Control
## GD level page: name, difficulty face, stats, play / practice / auto.

var params := {}
var entry := {}
var bg: GDBackground
var seed_label: Label
var auto_btn: GDButton


func _ready() -> void:
	entry = params.get("entry", {})
	GDUI.full_rect(self)
	bg = GDBackground.new()
	add_child(bg)
	var pr := Game.get_progress(entry["path"])
	var back := GDButton.make("circle", Color8(60, 200, 40), "back")
	GDUI.place(back, Vector2(0, 0), Vector2(56, 52), Vector2(84, 84))
	back.pressed.connect(func(): Game.goto("select"))
	add_child(back)
	var title := GDUI.gold_label(String(entry.get("title", "")), 56)
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	GDUI.place(title, Vector2(0.5, 0), Vector2(0, 60), Vector2(1000, 76))
	add_child(title)
	var by := GDUI.label("By %s" % entry.get("creator", ""), 26, Color8(255, 210, 70))
	GDUI.place(by, Vector2(0.5, 0), Vector2(0, 112), Vector2(800, 36))
	add_child(by)
	var ver := GDUI.label("[%s]" % entry.get("version", ""), 24)
	GDUI.place(ver, Vector2(0.5, 0), Vector2(0, 146), Vector2(800, 34))
	add_child(ver)
	# difficulty face (left)
	var face := FaceView.new()
	face.stars = float(entry.get("stars", 1.0))
	GDUI.place(face, Vector2(0.5, 0.5), Vector2(-370, -60), Vector2(200, 230))
	add_child(face)
	# play button
	var play := GDButton.make("circle", Color8(150, 230, 30), "play")
	play.icon_color = Color8(255, 255, 90)
	play.icon_scale = 0.55
	GDUI.place(play, Vector2(0.5, 0.5), Vector2(0, -75), Vector2(190, 190))
	play.pressed.connect(func(): _play(false))
	add_child(play)
	var prac := GDButton.make("circle", Color8(40, 200, 255), "practice")
	GDUI.place(prac, Vector2(0.5, 0.5), Vector2(160, -20), Vector2(80, 80))
	prac.pressed.connect(func(): _play(true))
	add_child(prac)
	var pl := GDUI.label("Practice", 18)
	GDUI.place(pl, Vector2(0.5, 0.5), Vector2(160, 32), Vector2(140, 26))
	add_child(pl)
	auto_btn = GDButton.make("check", Color.WHITE)
	auto_btn.toggled_on = bool(Game.get_meta("auto", false))
	GDUI.place(auto_btn, Vector2(0.5, 0.5), Vector2(-160, -20), Vector2(54, 54))
	auto_btn.pressed.connect(func():
		auto_btn.toggled_on = not auto_btn.toggled_on
		Game.set_meta("auto", auto_btn.toggled_on)
		auto_btn.queue_redraw())
	add_child(auto_btn)
	var al := GDUI.label("Auto", 18)
	GDUI.place(al, Vector2(0.5, 0.5), Vector2(-160, 32), Vector2(140, 26))
	add_child(al)
	# stats (right)
	var lines := [
		"Length: %s" % GDUI.fmt_time(float(entry.get("length", 0))),
		"BPM: %d" % int(entry.get("bpm", 0)),
		"Objects: %d" % int(entry.get("objects", 0)),
		"OD: %.1f" % float(entry.get("od", 5)),
		"Attempts: %d" % int(pr.get("attempts", 0)),
	]
	if pr.get("done", false):
		lines.append("Best: %s %.2f%%" % [pr.get("grade", ""), float(pr.get("acc", 0)) * 100.0])
	for i in lines.size():
		var l := GDUI.label(lines[i], 22, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
		GDUI.place(l, Vector2(0.5, 0.5), Vector2(390, -120 + i * 36), Vector2(260, 32))
		add_child(l)
	# progress bars
	var bars := PauseMenu.ProgressBars.new()
	bars.best = float(pr.get("best", 0.0))
	bars.best_practice = float(pr.get("practice", 0.0))
	GDUI.place(bars, Vector2(0.5, 1), Vector2(0, -190), Vector2(620, 130))
	add_child(bars)
	# song bar
	var song := GDUI.panel(GDUI.dark_style(14, 0.5))
	GDUI.place(song, Vector2(0.5, 1), Vector2(0, -78), Vector2(760, 54))
	add_child(song)
	var sl := GDUI.label("%s  -  %s" % [entry.get("artist", ""), entry.get("title", "")], 22, Color8(120, 220, 255))
	sl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	GDUI.place(sl, Vector2(0.5, 1), Vector2(0, -78), Vector2(730, 40))
	add_child(sl)
	# level variant (seed)
	var dice := GDButton.make("circle", Color8(255, 160, 40), "dice")
	GDUI.place(dice, Vector2(1, 1), Vector2(-70, -80), Vector2(84, 84))
	dice.pressed.connect(_reroll)
	add_child(dice)
	seed_label = GDUI.label("", 16)
	GDUI.place(seed_label, Vector2(1, 1), Vector2(-70, -26), Vector2(160, 24))
	add_child(seed_label)
	_update_seed()
	Game.play_menu_music(entry)
	Game.pregen(entry, _seed())


func _seed() -> int:
	return int(Game.get_progress(entry["path"]).get("seed", 0))


func _update_seed() -> void:
	seed_label.text = "Layout #%d" % (_seed() + 1)


func _reroll() -> void:
	var pr := Game.get_progress(entry["path"])
	pr["seed"] = _seed() + 1
	Game.save_progress()
	_update_seed()
	Game.pregen(entry, _seed())


func _play(practice: bool) -> void:
	Game.goto("game", {"entry": entry, "practice": practice, "auto": auto_btn.toggled_on, "seed": _seed()})


func _process(d: float) -> void:
	var vs := get_viewport_rect().size
	bg.view_size = vs
	bg.cam_x += d * 50.0
	bg.ground_y = 1.0e9


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_ESCAPE:
			Game.goto("select")
		elif e.keycode == KEY_ENTER or e.keycode == KEY_SPACE:
			_play(false)


class FaceView extends Control:
	var stars := 1.0

	func _draw() -> void:
		var f := OsuBeatmap.face_for(stars)
		var c := Vector2(size.x * 0.5, 90)
		GDDraw.draw_face(self, c, 72.0, f)
		var font := GDUI.font()
		GDDraw.text_outline(self, font, Vector2(0, 200), GDDraw.FACE_NAMES[f], 28, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, size.x)
		GDDraw.text_outline(self, font, Vector2(0, 230), "%.2f stars" % stars, 20, Color8(255, 220, 80), HORIZONTAL_ALIGNMENT_CENTER, size.x)
