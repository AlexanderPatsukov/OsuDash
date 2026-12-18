class_name CompleteScreen
extends Control
## "Level Complete" panel with GD stats and osu! accuracy / grade.

signal replay
signal exit_menu

var stats := {}


func _ready() -> void:
	GDUI.full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.35)
	GDUI.full_rect(dim)
	add_child(dim)
	var panel := GDUI.panel(GDUI.brown_style(26))
	GDUI.place(panel, Vector2(0.5, 0.5), Vector2(0, 40), Vector2(760, 470))
	add_child(panel)
	var title := GDUI.gold_label("Level Complete!", 52)
	GDUI.place(title, Vector2(0.5, 0.5), Vector2(0, -230), Vector2(800, 80))
	add_child(title)
	var name := GDUI.label(stats.get("name", ""), 26)
	GDUI.place(name, Vector2(0.5, 0.5), Vector2(0, -150), Vector2(700, 36))
	name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(name)
	var left := [
		"Attempts: %d" % stats.get("attempts", 1),
		"Jumps: %d" % stats.get("jumps", 0),
		"Time: %s" % GDUI.fmt_time(stats.get("time", 0.0)),
	]
	for i in left.size():
		var l := GDUI.gold_label(left[i], 30, HORIZONTAL_ALIGNMENT_LEFT)
		GDUI.place(l, Vector2(0.5, 0.5), Vector2(-150, -80 + i * 50), Vector2(380, 44))
		add_child(l)
	var grade := GDUI.label(stats.get("grade", "D"), 110, _grade_color(stats.get("grade", "D")))
	GDUI.place(grade, Vector2(0.5, 0.5), Vector2(230, -50), Vector2(220, 130))
	add_child(grade)
	var acc := GDUI.label("%.2f%%" % (stats.get("acc", 0.0) * 100.0), 32)
	GDUI.place(acc, Vector2(0.5, 0.5), Vector2(230, 40), Vector2(260, 40))
	add_child(acc)
	var counts := GDUI.label("300 x%d   100 x%d   50 x%d   miss x%d   combo %dx" % [
		stats.get("c300", 0), stats.get("c100", 0), stats.get("c50", 0), stats.get("miss", 0), stats.get("combo", 0)], 20)
	GDUI.place(counts, Vector2(0.5, 0.5), Vector2(0, 100), Vector2(720, 30))
	add_child(counts)
	if stats.get("new_best", false):
		var nb := GDUI.label("New best accuracy!", 20, Color8(120, 255, 80))
		GDUI.place(nb, Vector2(0.5, 0.5), Vector2(0, 132), Vector2(400, 28))
		add_child(nb)
	var b1 := GDButton.make("circle", Color8(60, 200, 40), "retry")
	GDUI.place(b1, Vector2(0.5, 0.5), Vector2(-90, 210), Vector2(110, 110))
	b1.pressed.connect(func(): replay.emit())
	add_child(b1)
	var b2 := GDButton.make("circle", Color8(60, 200, 40), "menu")
	GDUI.place(b2, Vector2(0.5, 0.5), Vector2(90, 210), Vector2(110, 110))
	b2.pressed.connect(func(): exit_menu.emit())
	add_child(b2)
	panel.scale = Vector2(0.3, 0.3)
	panel.pivot_offset = Vector2(380, 235)
	create_tween().tween_property(panel, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


static func _grade_color(g: String) -> Color:
	match g:
		"SS":
			return Color8(255, 240, 120)
		"S":
			return Color8(255, 210, 60)
		"A":
			return Color8(120, 255, 80)
		"B":
			return Color8(80, 170, 255)
		"C":
			return Color8(220, 100, 255)
	return Color8(255, 70, 70)
