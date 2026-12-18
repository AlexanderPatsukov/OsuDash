extends Control
## Geometry Dash style main menu.

var params := {}
var bg: GDBackground
var runners: MenuRunners
var logo: Label
var status: Label
var t := 0.0


func _ready() -> void:
	GDUI.full_rect(self)
	bg = GDBackground.new()
	add_child(bg)
	runners = MenuRunners.new()
	add_child(runners)
	logo = GDUI.gold_label("OSU! DASH", 104)
	GDUI.place(logo, Vector2(0.5, 0.0), Vector2(0, 110), Vector2(1000, 140))
	logo.pivot_offset = Vector2(500, 70)
	add_child(logo)
	var sub := GDUI.label("subscribe nekorezka gadi", 24, Color(1, 1, 1, 0.9))
	GDUI.place(sub, Vector2(0.5, 0.0), Vector2(0, 190), Vector2(800, 36))
	add_child(sub)
	var kit := GDButton.make("circle", Color8(255, 80, 200), "cube")
	kit.icon_scale = 0.75
	GDUI.place(kit, Vector2(0.5, 0.5), Vector2(-240, 30), Vector2(140, 140))
	kit.pressed.connect(func(): Game.goto("icons"))
	add_child(kit)
	var play := GDButton.make("circle", Color8(150, 230, 30), "play")
	play.icon_color = Color8(255, 255, 90)
	play.icon_scale = 0.55
	GDUI.place(play, Vector2(0.5, 0.5), Vector2(0, 30), Vector2(220, 220))
	play.pressed.connect(func(): Game.goto("select"))
	add_child(play)
	var imp := GDButton.make("circle", Color8(40, 190, 255), "folder")
	imp.icon_color = Color8(255, 220, 90)
	GDUI.place(imp, Vector2(0.5, 0.5), Vector2(240, 30), Vector2(140, 140))
	imp.pressed.connect(_import)
	add_child(imp)
	var labels := [["Icons", -240.0], ["Import", 240.0]]
	for l in labels:
		var lb := GDUI.label(l[0], 22)
		GDUI.place(lb, Vector2(0.5, 0.5), Vector2(l[1], 122), Vector2(200, 30))
		add_child(lb)
	var gear := GDButton.make("circle", Color8(60, 200, 40), "gear")
	GDUI.place(gear, Vector2(0, 1), Vector2(70, -70), Vector2(90, 90))
	gear.pressed.connect(func(): Game.goto("settings"))
	add_child(gear)
	var quit := GDButton.make("circle", Color8(230, 40, 40), "x")
	GDUI.place(quit, Vector2(0, 0), Vector2(44, 44), Vector2(64, 64))
	quit.pressed.connect(func(): Game.quit())
	add_child(quit)
	status = GDUI.label("", 20, Color(1, 1, 1, 0.85), HORIZONTAL_ALIGNMENT_RIGHT)
	GDUI.place(status, Vector2(1, 1), Vector2(-260, -30), Vector2(480, 30))
	add_child(status)
	var hint := GDUI.label("Drop .osz / .osu files or folders onto the window to import", 18, Color(1, 1, 1, 0.7))
	GDUI.place(hint, Vector2(0.5, 1), Vector2(0, -30), Vector2(800, 30))
	add_child(hint)
	Game.library_changed.connect(_update_status)
	Game.scan_status.connect(_on_scan_status)
	_update_status()
	if not Game.menu_music.playing and not Game.library.is_empty():
		Game.play_menu_music(Game.library[randi() % Game.library.size()])


func _on_scan_status(s: String) -> void:
	if s != "":
		status.text = s


func _update_status() -> void:
	if not is_inside_tree():
		return
	status.text = "%d beatmaps" % Game.library.size()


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


func _process(delta: float) -> void:
	t += delta
	var vs := get_viewport_rect().size
	bg.view_size = vs
	bg.cam_x += delta * 10.386 * GDC.BLOCK * 0.6
	bg.ground_y = vs.y - 120.0
	runners.ground_y = bg.ground_y
	runners.view_w = vs.x
	logo.scale = Vector2.ONE * (1.0 + 0.02 * sin(t * 2.0))


class MenuRunners extends Node2D:
	var ground_y := 600.0
	var view_w := 1280.0
	var items: Array = []    # [x, y(height above ground px), vy, mode, rot, p1, p2, speed]
	var spawn := 0.5
	var rng := RandomNumberGenerator.new()

	func _process(delta: float) -> void:
		spawn -= delta
		if spawn <= 0.0:
			spawn = rng.randf_range(1.5, 3.5)
			var modes := [GDC.CUBE, GDC.CUBE, GDC.SHIP, GDC.BALL, GDC.UFO, GDC.WAVE, GDC.ROBOT, GDC.SPIDER]
			var m: int = modes[rng.randi() % modes.size()]
			items.append([-60.0, 0.0 if m != GDC.SHIP and m != GDC.WAVE else rng.randf_range(80, 260), 0.0, m, 0.0,
				GDC.PALETTE[rng.randi() % 16], GDC.PALETTE[rng.randi() % 16], rng.randf_range(260, 420)])
		var i := 0
		while i < items.size():
			var it: Array = items[i]
			it[0] += it[7] * delta
			match int(it[3]):
				GDC.SHIP, GDC.WAVE:
					it[1] += sin(it[0] * 0.01) * 60.0 * delta
					it[4] = -cos(it[0] * 0.01) * 0.4
				_:
					it[2] -= 2400.0 * delta
					it[1] += it[2] * delta
					if it[1] <= 0.0:
						it[1] = 0.0
						it[2] = 0.0
						if rng.randf() < delta * 1.5:
							it[2] = 900.0
					if int(it[3]) == GDC.CUBE:
						if it[1] > 0.0:
							it[4] += delta * 7.0
						else:
							it[4] = snappedf(it[4], PI * 0.5)
					elif int(it[3]) == GDC.BALL:
						it[4] += delta * 8.0
			if it[0] > view_w + 80.0:
				items.remove_at(i)
				continue
			i += 1
		queue_redraw()

	func _draw() -> void:
		for it in items:
			var p := Vector2(it[0], ground_y - 32.0 - it[1])
			GDDraw.draw_icon(self, it[3], p, 1.0, it[4], it[5], it[6], false, it[0] * 0.01)
