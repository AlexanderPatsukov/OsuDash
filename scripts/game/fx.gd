class_name FX
extends Node2D
## Particles, rings, wave trail, checkpoints — all in world pixel space.

var parts: Array = []      # [pos, vel, life, max, size, col, shape, rot]
var rings: Array = []      # [pos, r0, r1, life, max, col, width]
var trail := PackedVector2Array()
var trail_on := false
var trail_col := Color.WHITE
var trail_width := 10.0
var checkpoints: Array = []  # Vector2 px
var rng := RandomNumberGenerator.new()


func clear_all() -> void:
	parts.clear()
	rings.clear()
	trail.clear()


func burst(p: Vector2, col: Color, n: int, speed: float, size: float, life: float, shape: int = 0) -> void:
	for i in n:
		var a := rng.randf() * TAU
		var v := Vector2(cos(a), sin(a)) * rng.randf_range(speed * 0.3, speed)
		parts.append([p, v, life * rng.randf_range(0.6, 1.0), life, size * rng.randf_range(0.6, 1.2), col, shape, rng.randf() * TAU])


func ring(p: Vector2, r0: float, r1: float, life: float, col: Color, width: float = 4.0) -> void:
	rings.append([p, r0, r1, life, life, col, width])


func explode(p: Vector2, c1: Color, c2: Color) -> void:
	burst(p, c1, 26, 900.0, 14.0, 0.7, 0)
	burst(p, c2, 18, 650.0, 10.0, 0.6, 0)
	burst(p, Color.WHITE, 10, 400.0, 8.0, 0.4, 1)
	ring(p, 10.0, 160.0, 0.45, Color(1, 1, 1, 0.9), 8.0)
	ring(p, 10.0, 90.0, 0.3, c1, 12.0)


func drag(p: Vector2, col: Color, dir: float) -> void:
	parts.append([p + Vector2(rng.randf_range(-6, 6), rng.randf_range(-3, 3)),
		Vector2(rng.randf_range(-260, -120), rng.randf_range(-80, -10) * dir), 0.35, 0.35, rng.randf_range(4, 8), col, 0, 0.0])


func fire(p: Vector2, col: Color) -> void:
	parts.append([p + Vector2(rng.randf_range(-4, 4), rng.randf_range(-4, 4)),
		Vector2(rng.randf_range(-420, -260), rng.randf_range(-60, 60)), 0.28, 0.28, rng.randf_range(6, 11), col, 1, 0.0])


func push_trail(p: Vector2) -> void:
	if trail.size() > 0 and trail[trail.size() - 1].distance_to(p) < 3.0:
		return
	trail.append(p)
	while trail.size() > 2 and trail[0].x < p.x - 9.0 * GDC.BLOCK:
		trail.remove_at(0)


func step(delta: float) -> void:
	var i := 0
	while i < parts.size():
		var q: Array = parts[i]
		q[2] -= delta
		if q[2] <= 0.0:
			parts.remove_at(i)
			continue
		q[0] += q[1] * delta
		q[1] *= 1.0 - minf(1.0, delta * 2.5)
		q[7] += delta * 6.0
		i += 1
	i = 0
	while i < rings.size():
		var r: Array = rings[i]
		r[3] -= delta
		if r[3] <= 0.0:
			rings.remove_at(i)
			continue
		i += 1
	queue_redraw()


func _draw() -> void:
	if trail.size() >= 2:
		var n := trail.size()
		var cols := PackedColorArray()
		for k in n:
			cols.append(Color(trail_col, float(k) / n))
		draw_polyline_colors(trail, cols, trail_width, true)
		draw_polyline(trail, Color(1, 1, 1, 0.5), trail_width * 0.35, true)
	for c in checkpoints:
		var dia := PackedVector2Array([c + Vector2(0, -26), c + Vector2(16, 0), c + Vector2(0, 26), c + Vector2(-16, 0)])
		draw_colored_polygon(dia, Color8(60, 255, 90))
		GDDraw.outline(self, dia, Color.BLACK, 3.0)
	for q in parts:
		var a: float = q[2] / q[3]
		var col: Color = q[5]
		var s: float = q[4] * (0.4 + 0.6 * a)
		if q[6] == 0:
			draw_set_transform(q[0], q[7], Vector2.ONE)
			draw_rect(Rect2(-s * 0.5, -s * 0.5, s, s), Color(col, a))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		else:
			draw_circle(q[0], s * 0.5, Color(col, a))
	for r in rings:
		var t: float = 1.0 - r[3] / r[4]
		var rad: float = lerpf(r[1], r[2], 1.0 - pow(1.0 - t, 3.0))
		var col2: Color = r[5]
		draw_arc(r[0], rad, 0.0, TAU, 48, Color(col2, col2.a * (1.0 - t)), r[6] * (1.0 - t * 0.7), true)
