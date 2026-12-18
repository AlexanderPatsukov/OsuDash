class_name HUD
extends Control
## In-game overlay: progress bar, osu! judgements, combo, accuracy, error bar.

var progress := 0.0
var show_percent := true
var practice := false
var judge: Judge
var player_screen := Vector2.ZERO
var show_judgements := true
var show_error_bar := true
var show_hp := true
var popups: Array = []   # [text, color, age, pos]
var flash := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func add_popup(kind: String) -> void:
	if not show_judgements or kind == "300":
		return
	var col := Color.WHITE
	var txt := kind
	match kind:
		"300":
			col = Color8(100, 210, 255)
		"100":
			col = Color8(120, 255, 80)
		"50":
			col = Color8(255, 200, 40)
		"0":
			col = Color8(255, 50, 50)
			txt = "X"
		"break":
			col = Color8(255, 120, 120)
			txt = "break"
	popups.append([txt, col, 0.0, player_screen + Vector2(0, -70)])
	if popups.size() > 12:
		popups.pop_front()


func step(delta: float) -> void:
	var i := 0
	while i < popups.size():
		popups[i][2] += delta
		if popups[i][2] > 0.6:
			popups.remove_at(i)
			continue
		i += 1
	if judge:
		for e in judge.errors:
			e[1] += delta
	flash = maxf(0.0, flash - delta * 3.0)
	queue_redraw()


func _draw() -> void:
	var f := GDUI.font()
	var w := size.x
	# ---- progress bar (GD style)
	var bw := minf(w * 0.42, 560.0)
	var bh := 18.0
	var bx := (w - bw) * 0.5
	var by := 14.0
	var outer := GDDraw.rrect_pts(Rect2(bx - 4, by - 4, bw + 8, bh + 8), 13.0)
	draw_colored_polygon(outer, Color(0, 0, 0, 0.75))
	var inner := GDDraw.rrect_pts(Rect2(bx, by, bw, bh), 9.0)
	draw_colored_polygon(inner, Color(0.12, 0.12, 0.12, 0.8))
	var fw := bw * clampf(progress, 0.0, 1.0)
	if fw > 4.0:
		var fill := GDDraw.rrect_pts(Rect2(bx, by, fw, bh), minf(9.0, fw * 0.5))
		var fc := Color8(90, 255, 60) if not practice else Color8(60, 200, 255)
		GDDraw.grad_poly(self, fill, fc.lightened(0.3), fc.darkened(0.15))
	if show_percent:
		GDDraw.text_outline(self, f, Vector2(bx + bw + 14, by + bh - 1), "%d%%" % int(progress * 100.0), 24, Color.WHITE)
	if practice:
		GDDraw.text_outline(self, f, Vector2(bx, by + bh + 30), "Practice", 20, Color8(60, 255, 90))
	if judge and show_hp:
		# ---- osu! style HP bar (top-left)
		var hr := Rect2(16, 16, 300, 12)
		draw_colored_polygon(GDDraw.rrect_pts(hr.grow(3), 8), Color(0, 0, 0, 0.7))
		var hw := hr.size.x * clampf(judge.hp, 0.0, 1.0)
		if hw > 3.0:
			var hc := Color8(120, 255, 80).lerp(Color8(255, 60, 60), clampf(1.0 - judge.hp * 2.0, 0.0, 1.0))
			GDDraw.grad_poly(self, GDDraw.rrect_pts(Rect2(hr.position, Vector2(hw, hr.size.y)), 6), hc.lightened(0.3), hc.darkened(0.2))
	if judge:
		# ---- combo bottom-left, accuracy top-right
		if judge.combo > 0:
			GDDraw.text_outline(self, f, Vector2(18, size.y - 18), "%dx" % judge.combo, 34, Color.WHITE)
		GDDraw.text_outline(self, f, Vector2(w - 220, 92), "%.2f%%" % (judge.accuracy() * 100.0), 26, Color.WHITE,
			HORIZONTAL_ALIGNMENT_RIGHT, 200)
		# ---- hit error bar
		if show_error_bar:
			var cx := w * 0.5
			var cy := size.y - 22.0
			var sc := 1300.0
			var w50 := judge.w50 * sc
			var w100 := judge.w100 * sc
			var w300 := judge.w300 * sc
			draw_rect(Rect2(cx - w50, cy - 3, w50 * 2.0, 6), Color8(255, 200, 40, 160))
			draw_rect(Rect2(cx - w100, cy - 3, w100 * 2.0, 6), Color8(120, 255, 80, 180))
			draw_rect(Rect2(cx - w300, cy - 3, w300 * 2.0, 6), Color8(100, 210, 255, 200))
			draw_rect(Rect2(cx - 1.5, cy - 12, 3, 24), Color.WHITE)
			for e in judge.errors:
				var a := clampf(1.0 - e[1] / 3.0, 0.0, 1.0)
				if a <= 0.0:
					continue
				var ex: float = cx + clampf(e[0], -judge.w50, judge.w50) * sc
				draw_rect(Rect2(ex - 1.5, cy - 10, 3, 20), Color(1, 1, 1, a * 0.85))
	# ---- popups
	for p in popups:
		var age: float = p[2]
		var a2 := clampf(1.0 - (age - 0.3) / 0.3, 0.0, 1.0)
		# pop by scaling, not by font size: every new size re-rasterises the glyphs
		var sc := 1.0 + 0.4 * maxf(0.0, 0.12 - age) / 0.12
		var pos: Vector2 = p[3] + Vector2(0, -age * 40.0)
		draw_set_transform(pos, 0.0, Vector2(sc, sc))
		GDDraw.text_outline(self, f, Vector2(-60, 0), p[0], 30, Color(p[1], a2), HORIZONTAL_ALIGNMENT_CENTER, 120)
		draw_set_transform(Vector2.ZERO)
	if flash > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, flash * 0.35))
