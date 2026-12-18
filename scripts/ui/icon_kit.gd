extends Control
## Icon kit ("garage"): pick primary / secondary colours, preview all modes.

var params := {}
var bg: GDBackground
var preview: Preview


func _ready() -> void:
	GDUI.full_rect(self)
	bg = GDBackground.new()
	add_child(bg)
	var back := GDButton.make("circle", Color8(60, 200, 40), "back")
	GDUI.place(back, Vector2(0, 0), Vector2(56, 52), Vector2(84, 84))
	back.pressed.connect(func():
		Game.save_settings()
		Game.goto("menu"))
	add_child(back)
	var title := GDUI.gold_label("Icon Kit", 54)
	GDUI.place(title, Vector2(0.5, 0), Vector2(0, 50), Vector2(600, 70))
	add_child(title)
	preview = Preview.new()
	GDUI.place(preview, Vector2(0.5, 0), Vector2(0, 180), Vector2(980, 130))
	add_child(preview)
	var panel := GDUI.panel(GDUI.brown_style(22))
	GDUI.place(panel, Vector2(0.5, 1), Vector2(0, -200), Vector2(1100, 330))
	add_child(panel)
	for row in 2:
		var key: String = ["p1", "p2"][row]
		var l := GDUI.label(["Primary colour", "Secondary colour"][row], 22)
		GDUI.place(l, Vector2(0.5, 1), Vector2(0, -335 + row * 150), Vector2(400, 30))
		add_child(l)
		var grid := Palette.new()
		grid.key = key
		grid.changed.connect(func(): preview.queue_redraw())
		GDUI.place(grid, Vector2(0.5, 1), Vector2(0, -270 + row * 150), Vector2(1060, 100))
		add_child(grid)


func _process(d: float) -> void:
	var vs := get_viewport_rect().size
	bg.view_size = vs
	bg.cam_x += d * 50.0
	bg.ground_y = 1.0e9


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_ESCAPE:
		Game.save_settings()
		Game.goto("menu")


class Preview extends Control:
	var t := 0.0

	func _process(d: float) -> void:
		t += d
		queue_redraw()

	func _draw() -> void:
		var n := 7
		for i in n:
			var c := Vector2(size.x * (i + 0.5) / n, size.y * 0.45)
			var rot := 0.0
			if i == GDC.BALL:
				rot = t * 3.0
			GDDraw.draw_icon(self, i, c, 1.25, rot, Game.p1(), Game.p2(), false, t)
			GDDraw.text_outline(self, GDUI.font(), Vector2(c.x - 70, size.y - 4), GDC.MODE_NAMES[i], 18, Color.WHITE,
				HORIZONTAL_ALIGNMENT_CENTER, 140)


class Palette extends Control:
	signal changed
	var key := "p1"
	const COLS := 16

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _cell(i: int) -> Rect2:
		var cw := size.x / COLS
		var ch := size.y / 2.0
		return Rect2((i % COLS) * cw + 4, (i / COLS) * ch + 4, cw - 8, ch - 8)

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			for i in GDC.PALETTE.size():
				if _cell(i).has_point(e.position):
					Game.settings[key] = i
					Game.sfx("click")
					changed.emit()
					queue_redraw()
					break

	func _draw() -> void:
		var cur := int(Game.settings[key])
		for i in GDC.PALETTE.size():
			var r := _cell(i)
			draw_rect(r.grow(3), Color.BLACK)
			draw_rect(r, GDC.PALETTE[i])
			if i == cur:
				draw_rect(r.grow(5), Color.WHITE, false, 4.0)
