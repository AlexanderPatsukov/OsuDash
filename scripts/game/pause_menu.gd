class_name PauseMenu
extends Control
## GD 2.x style pause screen.

signal resume
signal restart
signal toggle_practice
signal exit_menu

var level_name := ""
var best := 0.0
var best_practice := 0.0
var practice := false


func _ready() -> void:
	GDUI.full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	GDUI.full_rect(dim)
	add_child(dim)
	var title := GDUI.gold_label(level_name, 44)
	GDUI.place(title, Vector2(0.5, 0.0), Vector2(0, 70), Vector2(1100, 70))
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(title)
	var bars := ProgressBars.new()
	GDUI.place(bars, Vector2(0.5, 0.0), Vector2(0, 190), Vector2(640, 130))
	bars.best = best
	bars.best_practice = best_practice
	add_child(bars)
	var row := [
		["retry", Color8(60, 200, 40), 110.0, func(): restart.emit()],
		["play", Color8(80, 220, 40), 150.0, func(): resume.emit()],
		["practice", Color8(40, 200, 255) if not practice else Color8(255, 150, 40), 110.0, func(): toggle_practice.emit()],
		["menu", Color8(60, 200, 40), 110.0, func(): exit_menu.emit()],
	]
	var xs := [-270.0, -95.0, 95.0, 270.0]
	for i in row.size():
		var r: Array = row[i]
		var b := GDButton.make("circle", r[1], r[0])
		GDUI.place(b, Vector2(0.5, 0.5), Vector2(xs[i], 60), Vector2(r[2], r[2]))
		b.pressed.connect(r[3])
		add_child(b)
	var hint := GDUI.label("Practice mode: auto checkpoints" if not practice else "Exit practice", 18)
	GDUI.place(hint, Vector2(0.5, 0.5), Vector2(95, 140), Vector2(320, 30))
	add_child(hint)
	# volume sliders
	for i in 2:
		var key: String = ["music_volume", "sfx_volume"][i]
		var lb := GDUI.label(["Music", "SFX"][i], 22)
		GDUI.place(lb, Vector2(0.5, 1.0), Vector2(-300 + i * 380, -120), Vector2(120, 30))
		add_child(lb)
		var s := GDSlider.new()
		s.value = float(Game.settings[key])
		GDUI.place(s, Vector2(0.5, 1.0), Vector2(-120 + i * 380, -120), Vector2(240, 40))
		s.changed.connect(func(v):
			Game.settings[key] = v
			Game.save_settings())
		add_child(s)
	var keys := GDUI.label("Space / Click / Z / X — jump    Esc — pause    R — restart", 16, Color(1, 1, 1, 0.7))
	GDUI.place(keys, Vector2(0.5, 1.0), Vector2(0, -50), Vector2(900, 30))
	add_child(keys)


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		resume.emit()


class ProgressBars extends Control:
	var best := 0.0
	var best_practice := 0.0

	func _draw() -> void:
		var f := GDUI.font()
		var w := size.x
		for i in 2:
			var y := 10.0 + i * 62.0
			var v := best if i == 0 else best_practice
			var col := Color8(90, 255, 60) if i == 0 else Color8(60, 200, 255)
			GDDraw.text_outline(self, f, Vector2(0, y + 14), "Normal Mode" if i == 0 else "Practice Mode", 20, Color.WHITE,
				HORIZONTAL_ALIGNMENT_CENTER, w)
			var r := Rect2(40, y + 24, w - 80, 26)
			draw_colored_polygon(GDDraw.rrect_pts(r.grow(4), 15), Color.BLACK)
			draw_colored_polygon(GDDraw.rrect_pts(r, 12), Color8(40, 40, 40))
			var fw := r.size.x * clampf(v, 0.0, 1.0)
			if fw > 6.0:
				GDDraw.grad_poly(self, GDDraw.rrect_pts(Rect2(r.position, Vector2(fw, r.size.y)), minf(12.0, fw * 0.5)), col.lightened(0.3), col.darkened(0.2))
			GDDraw.text_outline(self, f, Vector2(r.position.x, r.position.y + 21), "%d%%" % int(v * 100.0), 20, Color.WHITE,
				HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
