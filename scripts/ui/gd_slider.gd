class_name GDSlider
extends Control
## GD style slider (rounded groove + round knob).

signal changed(value: float)

var value := 0.5
var min_value := 0.0
var max_value := 1.0
var step := 0.0
var _drag := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(240, 40)


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		_drag = e.pressed
		if e.pressed:
			_set_from(e.position.x)
		accept_event()
	elif e is InputEventMouseMotion and _drag:
		_set_from(e.position.x)
		accept_event()


func _set_from(px: float) -> void:
	var pad := size.y * 0.5
	var t := clampf((px - pad) / maxf(size.x - pad * 2.0, 1.0), 0.0, 1.0)
	var v := lerpf(min_value, max_value, t)
	if step > 0.0:
		v = snappedf(v, step)
	if v != value:
		value = v
		changed.emit(value)
	queue_redraw()


func _draw() -> void:
	var pad := size.y * 0.5
	var cy := size.y * 0.5
	var groove := Rect2(pad * 0.5, cy - 7, size.x - pad, 14)
	draw_colored_polygon(GDDraw.rrect_pts(groove.grow(3), 10), Color.BLACK)
	draw_colored_polygon(GDDraw.rrect_pts(groove, 7), Color8(70, 70, 70))
	var t := (value - min_value) / maxf(max_value - min_value, 0.0001)
	var kx := pad + t * (size.x - pad * 2.0)
	var fill := Rect2(groove.position, Vector2(maxf(kx - groove.position.x, 8.0), groove.size.y))
	GDDraw.grad_poly(self, GDDraw.rrect_pts(fill, 7), Color8(130, 255, 80), Color8(60, 180, 30))
	var r := size.y * 0.42
	draw_circle(Vector2(kx, cy), r + 3.0, Color.BLACK)
	GDDraw.grad_poly(self, GDDraw.circle_pts(Vector2(kx, cy), r, 28), Color8(255, 255, 255), Color8(180, 180, 180))
