class_name GDButton
extends Control
## Bouncy Geometry Dash style button drawn procedurally.

signal pressed

var shape := "circle"          # circle | rect | icon
var color := Color8(102, 214, 46)
var border := Color(0, 0, 0)
var text := ""
var font_size := 26
var icon := ""
var icon_color := Color.WHITE
var icon_scale := 0.62
var toggled_on := false
var enabled := true
var press_scale := 1.22
var _pressing := false
var _tween: Tween


static func make(p_shape: String, p_color: Color, p_icon: String = "", p_text: String = "") -> GDButton:
	var b := GDButton.new()
	b.shape = p_shape
	b.color = p_color
	b.icon = p_icon
	b.text = p_text
	return b


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	pivot_offset = size * 0.5
	resized.connect(func(): pivot_offset = size * 0.5)
	mouse_exited.connect(func():
		if _pressing:
			_pressing = false
			_bounce(1.0))


func _gui_input(e: InputEvent) -> void:
	if not enabled:
		return
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			_pressing = true
			_bounce(press_scale)
			accept_event()
		elif _pressing:
			_pressing = false
			_bounce(1.0)
			accept_event()
			if Rect2(Vector2.ZERO, size).has_point(e.position):
				Game.sfx("click")
				pressed.emit()


func _bounce(target: float) -> void:
	if _tween:
		_tween.kill()
	_tween = create_tween()
	if target > 1.0:
		_tween.tween_property(self, "scale", Vector2.ONE * target, 0.32).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	else:
		_tween.tween_property(self, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


func _draw() -> void:
	var c := size * 0.5
	var col := color if enabled else color.darkened(0.5)
	match shape:
		"circle":
			var r := minf(size.x, size.y) * 0.5 - 3.0
			draw_circle(c + Vector2(0, 5), r, Color(0, 0, 0, 0.3))
			draw_circle(c, r, border)
			GDDraw.grad_poly(self, GDDraw.circle_pts(c, r - 5.0, 48), col.lightened(0.28), col.darkened(0.22))
			draw_arc(c, r - 10.0, PI * 1.1, PI * 1.6, 12, Color(1, 1, 1, 0.35), maxf(r * 0.07, 3.0), true)
			if icon != "":
				GDDraw.draw_ui_icon(self, icon, c, r * 2.0 * icon_scale, icon_color)
		"rect":
			var rr := Rect2(Vector2(2, 2), size - Vector2(4, 4))
			var pts := GDDraw.rrect_pts(rr, minf(16.0, size.y * 0.3))
			var sh := GDDraw.rrect_pts(rr.grow(-1).abs(), minf(16.0, size.y * 0.3))
			var shp := PackedVector2Array()
			for p in sh:
				shp.append(p + Vector2(0, 4))
			draw_colored_polygon(shp, Color(0, 0, 0, 0.3))
			draw_colored_polygon(pts, border)
			var inner := GDDraw.rrect_pts(rr.grow(-4), minf(12.0, size.y * 0.25))
			GDDraw.grad_poly(self, inner, col.lightened(0.25), col.darkened(0.2))
			draw_line(Vector2(14, 10), Vector2(size.x - 14, 10), Color(1, 1, 1, 0.3), 3.0)
			var tx_off := 0.0
			if icon != "":
				var ic := Vector2(size.y * 0.55, size.y * 0.5)
				GDDraw.draw_ui_icon(self, icon, ic, size.y * 0.6, icon_color)
				tx_off = size.y * 0.4
			if text != "":
				var f := GDUI.font()
				var asc := f.get_ascent(font_size) - f.get_descent(font_size)
				GDDraw.text_outline(self, f, Vector2(tx_off, size.y * 0.5 + asc * 0.5 - 2.0), text, font_size, Color.WHITE,
					HORIZONTAL_ALIGNMENT_CENTER, size.x - tx_off)
		"icon":
			if icon != "":
				GDDraw.draw_ui_icon(self, icon, c, minf(size.x, size.y) * icon_scale, icon_color)
		"check":
			var rr2 := Rect2(Vector2(3, 3), size - Vector2(6, 6))
			draw_colored_polygon(GDDraw.rrect_pts(rr2, 8.0), border)
			draw_colored_polygon(GDDraw.rrect_pts(rr2.grow(-4), 6.0), Color8(60, 60, 60) if not toggled_on else Color8(30, 30, 30))
			if toggled_on:
				var ck := PackedVector2Array([c + Vector2(-0.3, 0) * size.x, c + Vector2(-0.08, 0.24) * size.x, c + Vector2(0.32, -0.26) * size.x])
				draw_polyline(ck, Color.BLACK, size.x * 0.22)
				draw_polyline(ck, Color8(100, 255, 40), size.x * 0.13)
