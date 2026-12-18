class_name GDBackground
extends Node2D
## GD style tiled background + ground/ceiling strips with the glowing line.

var view_size := Vector2(1280, 720)
var origin_center := false
var cam_x := 0.0          # world px used for horizontal scrolling
var cam_y := 0.0
var ground_y := 1.0e9     # screen y (local) of ground line; >= 1e8 => none
var ceil_y := -1.0e9      # screen y (local) of ceiling line; <= -1e8 => none
var bg_color := Color8(40, 125, 255)
var ground_color := Color8(0, 86, 230)
var line_color := Color(1, 1, 1)
var pulse := 0.0
var kiai_target := 0.0
var kiai := 0.0
var _parts: Array = []    # kiai particles [pos, vel, size, rot, spin, life]
var _rng := RandomNumberGenerator.new()


func _process(d: float) -> void:
	kiai = move_toward(kiai, kiai_target, d * 1.5)
	# floating squares during kiai (chorus) sections
	if kiai > 0.05 and not GDDraw.low_detail and _rng.randf() < d * 26.0 * kiai:
		var tl := -view_size * 0.5 if origin_center else Vector2.ZERO
		_parts.append([tl + Vector2(_rng.randf_range(0.0, view_size.x * 1.2), view_size.y + 30.0),
			Vector2(_rng.randf_range(-160.0, -60.0), _rng.randf_range(-170.0, -80.0)),
			_rng.randf_range(8.0, 22.0), _rng.randf() * TAU, _rng.randf_range(-2.0, 2.0), 0.0])
	var i := 0
	while i < _parts.size():
		var p: Array = _parts[i]
		p[0] += p[1] * d
		p[3] += p[4] * d
		p[5] += d
		if p[5] > 7.0 or p[0].y < (-view_size.y * 0.5 if origin_center else 0.0) - 40.0:
			_parts.remove_at(i)
		else:
			i += 1
	queue_redraw()


func _draw() -> void:
	var tl := -view_size * 0.5 if origin_center else Vector2.ZERO
	var tex := GDDraw.bg_texture()
	var tile := 640.0 if tex.get_width() == 256 else maxf(view_size.y, 512.0)
	var offx := fposmod(-cam_x * 0.1, tile)
	var offy := fposmod(cam_y * 0.05, tile)
	var bgc := bg_color.lightened(pulse * 0.08)
	var nx := int(ceilf(view_size.x / tile)) + 1
	var ny := int(ceilf(view_size.y / tile)) + 1
	for ix in range(-1, nx):
		for iy in range(-1, ny):
			draw_texture_rect(tex, Rect2(tl + Vector2(ix * tile + offx, iy * tile + offy), Vector2(tile, tile)), false, bgc)
	# subtle vertical shading
	var shade := PackedVector2Array([tl, tl + Vector2(view_size.x, 0), tl + view_size, tl + Vector2(0, view_size.y)])
	draw_polygon(shade, PackedColorArray([Color(1, 1, 1, 0.06), Color(1, 1, 1, 0.06), Color(0, 0, 0, 0.22), Color(0, 0, 0, 0.22)]))
	for p in _parts:
		var a := 0.28 * kiai * minf(1.0, p[5] * 2.0) * (1.0 + pulse * 0.8)
		var s: float = p[2] * (1.0 + pulse * 0.25)
		draw_set_transform(p[0], p[3])
		draw_rect(Rect2(-s * 0.5, -s * 0.5, s, s), Color(1, 1, 1, a * 0.35))
		draw_rect(Rect2(-s * 0.5, -s * 0.5, s, s), Color(1, 1, 1, a), false, 2.0)
	draw_set_transform(Vector2.ZERO)
	if ground_y < 1.0e8:
		_strip(tl, ground_y, tl.y + view_size.y + 4.0, false)
	if ceil_y > -1.0e8:
		_strip(tl, tl.y - 4.0, ceil_y, true)


func _strip(tl: Vector2, y0: float, y1: float, is_ceil: bool) -> void:
	if y1 <= y0:
		return
	var gt := GDDraw.ground_texture()
	var tile := 128.0 if gt.get_width() == 128 else 256.0
	var offx := fposmod(-cam_x, tile)
	var r := Rect2(tl.x, y0, view_size.x, y1 - y0)
	draw_rect(r, ground_color.darkened(0.15))
	var start_y := y0 if not is_ceil else y1 - ceilf((y1 - y0) / tile) * tile
	var ny := int(ceilf((y1 - y0) / tile)) + 1
	var nx := int(ceilf(view_size.x / tile)) + 2
	for iy in ny:
		var ty := start_y + iy * tile
		if ty >= y1:
			break
		for ix in range(-1, nx):
			var tx := tl.x + ix * tile + offx
			var dst := Rect2(tx, ty, tile, tile)
			var clip := dst.intersection(r)
			if clip.size.x <= 0.0 or clip.size.y <= 0.0:
				continue
			var sc := gt.get_width() / tile
			var src := Rect2((clip.position - dst.position) * sc, clip.size * sc)
			draw_texture_rect_region(gt, clip, src, ground_color)
	# depth shading
	var edge := y0 if not is_ceil else y1
	var far := y1 if not is_ceil else y0
	var sh := PackedVector2Array([Vector2(tl.x, edge), Vector2(tl.x + view_size.x, edge), Vector2(tl.x + view_size.x, far), Vector2(tl.x, far)])
	draw_polygon(sh, PackedColorArray([Color(0, 0, 0, 0.0), Color(0, 0, 0, 0.0), Color(0, 0, 0, 0.45), Color(0, 0, 0, 0.45)]))
	# glowing line, fading at the screen edges
	var lc := line_color
	var a := 0.85 + pulse * 0.15
	var w := view_size.x
	var pts := PackedVector2Array([Vector2(tl.x, edge - 1.5), Vector2(tl.x + w * 0.5, edge - 1.5), Vector2(tl.x + w, edge - 1.5),
		Vector2(tl.x + w, edge + 1.5), Vector2(tl.x + w * 0.5, edge + 1.5), Vector2(tl.x, edge + 1.5)])
	var cols := PackedColorArray([Color(lc, 0.0), Color(lc, a), Color(lc, 0.0), Color(lc, 0.0), Color(lc, a), Color(lc, 0.0)])
	draw_polygon(pts, cols)
	var gl := PackedVector2Array([Vector2(tl.x, edge), Vector2(tl.x + w * 0.5, edge), Vector2(tl.x + w, edge),
		Vector2(tl.x + w, edge + (10.0 if not is_ceil else -10.0)), Vector2(tl.x + w * 0.5, edge + (10.0 if not is_ceil else -10.0)), Vector2(tl.x, edge + (10.0 if not is_ceil else -10.0))])
	draw_polygon(gl, PackedColorArray([Color(lc, 0.0), Color(lc, 0.25 * a), Color(lc, 0.0), Color(lc, 0.0), Color(lc, 0.0), Color(lc, 0.0)]))
