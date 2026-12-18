class_name GDDraw
extends RefCounted
## Procedural Geometry Dash style drawing helpers (icons, objects, faces).

const OUT := Color(0, 0, 0)

static var low_detail := false     # Low Detail Mode: skip purely decorative drawing
static var _bg_tex: ImageTexture
static var _ground_tex: ImageTexture


# ------------------------------------------------------------ primitives

static func circle_pts(c: Vector2, r: float, n: int = 40) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a := TAU * i / n
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	return pts


static func ellipse_pts(c: Vector2, rx: float, ry: float, n: int = 40) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a := TAU * i / n
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	return pts


static func rrect_pts(r: Rect2, rad: float, seg: int = 6) -> PackedVector2Array:
	var pts := PackedVector2Array()
	rad = minf(rad, minf(r.size.x, r.size.y) * 0.5)
	var corners := [
		[r.position + Vector2(r.size.x - rad, rad), -PI * 0.5],
		[r.position + Vector2(r.size.x - rad, r.size.y - rad), 0.0],
		[r.position + Vector2(rad, r.size.y - rad), PI * 0.5],
		[r.position + Vector2(rad, rad), PI],
	]
	for c in corners:
		for i in seg + 1:
			var a: float = c[1] + (PI * 0.5) * i / seg
			pts.append(c[0] + Vector2(cos(a), sin(a)) * rad)
	return pts


static func grad_poly(ci: CanvasItem, pts: PackedVector2Array, top: Color, bot: Color) -> void:
	if pts.size() < 3:
		return
	var miny := INF
	var maxy := -INF
	for p in pts:
		miny = minf(miny, p.y)
		maxy = maxf(maxy, p.y)
	var span := maxf(maxy - miny, 0.001)
	var cols := PackedColorArray()
	for p in pts:
		cols.append(top.lerp(bot, (p.y - miny) / span))
	ci.draw_polygon(pts, cols)


static func outline(ci: CanvasItem, pts: PackedVector2Array, col: Color, w: float) -> void:
	if pts.size() < 2:
		return
	var closed := pts.duplicate()
	closed.append(pts[0])
	ci.draw_polyline(closed, col, w, true)


static func fill_outline(ci: CanvasItem, pts: PackedVector2Array, fill: Color, line: Color, w: float) -> void:
	ci.draw_colored_polygon(pts, fill)
	outline(ci, pts, line, w)


static func text_outline(ci: CanvasItem, font: Font, pos: Vector2, text: String, size: int, col: Color,
		align: int = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0, osize: int = -1) -> void:
	if osize < 0:
		osize = maxi(int(size * 0.28), 3)
	ci.draw_string_outline(font, pos, text, align, width, size, osize, Color(0, 0, 0, col.a))
	ci.draw_string(font, pos, text, align, width, size, col)


# ------------------------------------------------------------ icons
# All icons are drawn in a 64x64 local box centred on the origin.

static func draw_icon(ci: CanvasItem, mode: int, pos: Vector2, scale: float, rot: float,
		p1: Color, p2: Color, flip_y: bool = false, anim: float = 0.0) -> void:
	ci.draw_set_transform(pos, rot, Vector2(scale, scale * (-1.0 if flip_y else 1.0)))
	match mode:
		GDC.CUBE:
			_cube(ci, p1, p2)
		GDC.SHIP:
			_ship(ci, p1, p2)
		GDC.BALL:
			_ball(ci, p1, p2)
		GDC.UFO:
			_ufo(ci, p1, p2)
		GDC.WAVE:
			_wave(ci, p1, p2)
		GDC.ROBOT:
			_robot(ci, p1, p2, anim)
		GDC.SPIDER:
			_spider(ci, p1, p2, anim)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


static func _cube_at(ci: CanvasItem, o: Vector2, s: float, p1: Color, p2: Color) -> void:
	var r := Rect2(o + Vector2(-30, -30) * s, Vector2(60, 60) * s)
	ci.draw_rect(r, OUT)
	ci.draw_rect(r.grow(-4.0 * s), p1)
	ci.draw_rect(Rect2(r.position + Vector2(4, 4) * s, Vector2(52, 6) * s), p1.lightened(0.25))
	var inner := Rect2(o + Vector2(-17, -17) * s, Vector2(34, 34) * s)
	ci.draw_rect(inner, OUT)
	ci.draw_rect(inner.grow(-3.5 * s), p2)
	ci.draw_rect(Rect2(o + Vector2(-11, -9) * s, Vector2(7, 9) * s), OUT)
	ci.draw_rect(Rect2(o + Vector2(4, -9) * s, Vector2(7, 9) * s), OUT)
	ci.draw_rect(Rect2(o + Vector2(-11, 4) * s, Vector2(22, 5) * s), OUT)


static func _cube(ci: CanvasItem, p1: Color, p2: Color) -> void:
	_cube_at(ci, Vector2.ZERO, 1.0, p1, p2)


static func _ship(ci: CanvasItem, p1: Color, p2: Color) -> void:
	_cube_at(ci, Vector2(-4, -16), 0.5, p1, p2)
	var body := PackedVector2Array([Vector2(-34, -4), Vector2(-26, -12), Vector2(12, -12),
		Vector2(36, 4), Vector2(14, 16), Vector2(-26, 16), Vector2(-34, 8)])
	fill_outline(ci, body, p1, OUT, 4.0)
	var stripe := PackedVector2Array([Vector2(-24, 1), Vector2(18, 1), Vector2(26, 6), Vector2(14, 11), Vector2(-24, 11)])
	fill_outline(ci, stripe, p2, OUT, 3.0)
	ci.draw_line(Vector2(-24, -8), Vector2(10, -8), p1.lightened(0.35), 3.0)


static func _ball(ci: CanvasItem, p1: Color, p2: Color) -> void:
	ci.draw_circle(Vector2.ZERO, 31.0, OUT)
	ci.draw_circle(Vector2.ZERO, 27.0, p1)
	ci.draw_circle(Vector2.ZERO, 17.0, OUT)
	ci.draw_circle(Vector2.ZERO, 14.0, p2)
	for i in 4:
		var a := PI * 0.5 * i
		var d := Vector2(cos(a), sin(a))
		ci.draw_line(d * 17.0, d * 29.0, OUT, 4.0)
	ci.draw_circle(Vector2.ZERO, 5.0, OUT)


static func _ufo(ci: CanvasItem, p1: Color, p2: Color) -> void:
	var dome := PackedVector2Array()
	for i in 21:
		var a := PI + PI * i / 20.0
		dome.append(Vector2(cos(a) * 18.0, sin(a) * 20.0 - 2.0))
	ci.draw_colored_polygon(dome, Color(0.75, 0.95, 1.0, 0.55))
	_cube_at(ci, Vector2(0, -11), 0.36, p1, p2)
	outline(ci, dome, OUT, 3.0)
	var saucer := ellipse_pts(Vector2(0, 6), 32, 11, 36)
	fill_outline(ci, saucer, p1, OUT, 4.0)
	var band := ellipse_pts(Vector2(0, 7), 20, 5, 24)
	fill_outline(ci, band, p2, OUT, 2.5)


static func _wave(ci: CanvasItem, p1: Color, p2: Color) -> void:
	var outer := PackedVector2Array([Vector2(30, 0), Vector2(-22, -22), Vector2(-10, 0), Vector2(-22, 22)])
	fill_outline(ci, outer, p1, OUT, 4.0)
	var inner := PackedVector2Array([Vector2(14, 0), Vector2(-12, -10), Vector2(-5, 0), Vector2(-12, 10)])
	fill_outline(ci, inner, p2, OUT, 2.5)


static func _robot(ci: CanvasItem, p1: Color, p2: Color, anim: float) -> void:
	var sw := sin(anim * TAU) * 8.0
	for side in [1.0, -1.0]:
		var hip := Vector2(-4.0 * side, 10)
		var knee := Vector2(-4.0 * side + sw * side * 0.6 + 6.0, 20)
		var foot := Vector2(-4.0 * side + sw * side, 30)
		var leg := PackedVector2Array([hip, knee, foot])
		ci.draw_polyline(leg, OUT, 11.0)
		ci.draw_polyline(leg, p2 if side > 0.0 else p2.darkened(0.25), 6.0)
		ci.draw_rect(Rect2(foot + Vector2(-9, -3), Vector2(22, 8)), OUT)
		ci.draw_rect(Rect2(foot + Vector2(-7, -1), Vector2(18, 4)), p1)
	var body := PackedVector2Array([Vector2(-26, -30), Vector2(22, -30), Vector2(30, -18), Vector2(30, 12), Vector2(-26, 12)])
	fill_outline(ci, body, p1, OUT, 4.0)
	ci.draw_line(Vector2(-22, -25), Vector2(18, -25), p1.lightened(0.3), 3.0)
	var visor := Rect2(Vector2(-4, -20), Vector2(28, 18))
	ci.draw_rect(visor.grow(3), OUT)
	ci.draw_rect(visor, p2)
	ci.draw_rect(Rect2(Vector2(10, -16), Vector2(7, 9)), OUT)
	ci.draw_rect(Rect2(Vector2(-22, -6), Vector2(14, 6)), OUT)


static func _spider(ci: CanvasItem, p1: Color, p2: Color, anim: float) -> void:
	var sw := sin(anim * TAU) * 6.0
	for i in 4:
		var bx := -18.0 + i * 12.0
		var kx := bx + (sw if i % 2 == 0 else -sw) * 0.6
		ci.draw_polyline(PackedVector2Array([Vector2(bx, 2), Vector2(kx - 4, 14), Vector2(kx + 2, 28)]), OUT, 8.0)
		ci.draw_polyline(PackedVector2Array([Vector2(bx, 2), Vector2(kx - 4, 14), Vector2(kx + 2, 28)]), p2, 4.0)
	var head := ellipse_pts(Vector2(0, -6), 26, 16, 32)
	fill_outline(ci, head, p1, OUT, 4.0)
	var eye := ellipse_pts(Vector2(8, -8), 9, 7, 20)
	fill_outline(ci, eye, p2, OUT, 3.0)
	ci.draw_circle(Vector2(10, -8), 3.0, OUT)


# ------------------------------------------------------------ level objects

static func draw_spike(ci: CanvasItem, x: float, y: float, small: bool, flip: bool, line: Color) -> void:
	var B := GDC.BLOCK
	var hgt := 0.5 if small else 1.0
	var base_y := y if not flip else y + 1.0
	var tip_y := base_y + (hgt if not flip else -hgt)
	var p0 := GDC.w2s(x + 0.06, base_y)
	var p1 := GDC.w2s(x + 0.94, base_y)
	var p2 := GDC.w2s(x + 0.5, tip_y)
	var tri := PackedVector2Array([p0, p2, p1])
	ci.draw_colored_polygon(tri, Color(0.02, 0.02, 0.04))
	var c := (p0 + p1 + p2) / 3.0
	if not low_detail:
		var inner := PackedVector2Array([p0.lerp(c, 0.28), p2.lerp(c, 0.28), p1.lerp(c, 0.28)])
		outline(ci, inner, Color(line, 0.22), 2.0)
	ci.draw_polyline(PackedVector2Array([p0, p2, p1]), line, 3.0, true)
	ci.draw_line(p0, p1, Color(line, 0.45), 2.0)
	var _u := B


static func draw_block_rect(ci: CanvasItem, r: Rect2, line: Color, left: bool, right: bool, top: bool, bottom: bool) -> void:
	# r in screen px (y down)
	ci.draw_rect(r, Color(0.02, 0.02, 0.05))
	var B := GDC.BLOCK
	var gl := Color(line, 0.10)
	var gx := ceilf(r.position.x / B) * B
	while gx < r.end.x:
		ci.draw_line(Vector2(gx, r.position.y), Vector2(gx, r.end.y), gl, 2.0)
		gx += B
	var gy := ceilf(r.position.y / B) * B
	while gy < r.end.y:
		ci.draw_line(Vector2(r.position.x, gy), Vector2(r.end.x, gy), gl, 2.0)
		gy += B
	var glow := Color(line, 0.28)
	# soft outer glow above / below exposed faces
	if top and not low_detail:
		ci.draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), Vector2(r.end.x, r.position.y - B * 0.4), Vector2(r.position.x, r.position.y - B * 0.4)]),
			PackedColorArray([Color(line, 0.14), Color(line, 0.14), Color(line, 0.0), Color(line, 0.0)]))
	if bottom and not low_detail:
		ci.draw_polygon(PackedVector2Array([Vector2(r.position.x, r.end.y), r.end, Vector2(r.end.x, r.end.y + B * 0.3), Vector2(r.position.x, r.end.y + B * 0.3)]),
			PackedColorArray([Color(line, 0.10), Color(line, 0.10), Color(line, 0.0), Color(line, 0.0)]))
	if top:
		ci.draw_line(r.position + Vector2(0, 5), Vector2(r.end.x, r.position.y + 5), glow, 3.0)
		ci.draw_line(r.position, Vector2(r.end.x, r.position.y), line, 3.0)
	if bottom:
		ci.draw_line(Vector2(r.position.x, r.end.y), r.end, line, 3.0)
	if left:
		ci.draw_line(r.position + Vector2(5, 0), Vector2(r.position.x + 5, r.end.y), glow, 3.0)
		ci.draw_line(r.position, Vector2(r.position.x, r.end.y), line, 3.0)
	if right:
		ci.draw_line(Vector2(r.end.x - 5, r.position.y), Vector2(r.end.x - 5, r.end.y), glow, 3.0)
		ci.draw_line(Vector2(r.end.x, r.position.y), r.end, line, 3.0)


static func draw_pad(ci: CanvasItem, x: float, y: float, kind: int, flip: bool, t: float) -> void:
	var col: Color = GDC.PAD_COLORS[kind]
	var base := GDC.w2s(x + 0.5, y + (1.0 if flip else 0.0))
	var dir := 1.0 if flip else -1.0
	var pts := PackedVector2Array()
	for i in 17:
		var a := PI * i / 16.0
		pts.append(base + Vector2(-cos(a) * 26.0, dir * sin(a) * 12.0))
	ci.draw_colored_polygon(pts, col)
	outline(ci, pts, Color(1, 1, 1, 0.9), 2.0)
	var glow := 0.5 + 0.5 * sin(t * 8.0)
	for i in 3:
		var h := 14.0 + i * 10.0 + glow * 4.0
		ci.draw_line(base + Vector2(-14 + i * 14, dir * 14.0), base + Vector2(-14 + i * 14, dir * h), Color(col, 0.35), 3.0)


static func draw_orb(ci: CanvasItem, p: Vector2, kind: int, pulse: float, t: float, used: bool) -> void:
	var col: Color = GDC.ORB_COLORS[kind]
	var B := GDC.BLOCK
	var r := B * 0.36 * (1.0 + pulse * 0.12)
	if not used:
		ci.draw_circle(p, r * 2.0, Color(col, 0.10 + pulse * 0.1))
	# rotating dashed ring
	var ring_r := r * 1.55
	for i in 8:
		var a0 := t * 1.6 + TAU * i / 8.0
		ci.draw_arc(p, ring_r, a0, a0 + TAU / 16.0, 6, Color(col.lightened(0.3), 0.85), 3.0, true)
	ci.draw_circle(p, r + 4.0, Color(1, 1, 1))
	ci.draw_circle(p, r, col if kind != GDC.ORB_BLACK else Color(0.08, 0.08, 0.08))
	ci.draw_circle(p + Vector2(-r * 0.3, -r * 0.3), r * 0.35, Color(1, 1, 1, 0.45))
	if used:
		ci.draw_circle(p, r + 4.0, Color(1, 1, 1, 0.35))


static func portal_color(kind: int, data: Dictionary) -> Color:
	match kind:
		GDC.PORTAL_MODE:
			return GDC.MODE_PORTAL_COLORS[data.get("mode", 0)]
		GDC.PORTAL_GRAVITY:
			return Color8(40, 160, 255) if data.get("gs", 1.0) > 0.0 else Color8(255, 220, 0)
		GDC.PORTAL_SIZE:
			return Color8(255, 60, 200) if data.get("mini", false) else Color8(60, 255, 90)
		GDC.PORTAL_MIRROR:
			return Color8(255, 140, 0) if data.get("mirror", false) else Color8(40, 160, 255)
		GDC.PORTAL_SPEED:
			return GDC.SPEED_COLORS[data.get("speed", 1)]
	return Color.WHITE


static func draw_portal(ci: CanvasItem, p: Vector2, kind: int, data: Dictionary, t: float, pulse: float, font: Font) -> void:
	var col := portal_color(kind, data)
	var B := GDC.BLOCK
	if kind == GDC.PORTAL_SPEED:
		var n: int = [1, 2, 2, 3, 4][data.get("speed", 1)]
		var w := 18.0
		var total := n * w
		for i in n:
			var cx := p.x - total * 0.5 + i * w + 6.0
			var chev := PackedVector2Array([Vector2(cx - 12, p.y - 36), Vector2(cx + 8, p.y), Vector2(cx - 12, p.y + 36),
				Vector2(cx - 2, p.y + 36), Vector2(cx + 18, p.y), Vector2(cx - 2, p.y - 36)])
			ci.draw_colored_polygon(chev, col)
			outline(ci, chev, Color(1, 1, 1, 0.9), 2.5)
		ci.draw_circle(p, 50.0, Color(col, 0.08 + pulse * 0.08))
		return
	var h := B * (1.35 if kind != GDC.PORTAL_SIZE else 1.05)
	var w2 := B * 0.42
	# glow
	ci.draw_colored_polygon(ellipse_pts(p, w2 * 1.9, h * 1.15, 32), Color(col, 0.10 + 0.10 * pulse))
	# back half
	var back := PackedVector2Array()
	var front := PackedVector2Array()
	for i in 25:
		var a := -PI * 0.5 + PI * i / 24.0
		front.append(p + Vector2(cos(a) * w2, sin(a) * h))
		back.append(p + Vector2(-cos(a) * w2, sin(a) * h))
	ci.draw_polyline(back, Color(col.darkened(0.3), 0.9), 9.0, true)
	ci.draw_polyline(front, col, 11.0, true)
	ci.draw_polyline(front, Color(1, 1, 1, 0.9), 3.0, true)
	# frame spikes (GD portal side decoration)
	for i in 5:
		var fy := p.y - h * 0.8 + i * h * 0.4
		var ex := p.x + w2 + 6.0 + 4.0 * sin(t * 6.0 + i)
		ci.draw_line(Vector2(p.x + w2 * 0.6, fy), Vector2(ex + 10.0, fy), Color(col, 0.8), 4.0)
	# particles
	for i in 6:
		var ph := fmod(t * 0.9 + i / 6.0, 1.0)
		var py := p.y + (ph - 0.5) * h * 1.8
		ci.draw_circle(Vector2(p.x - 8.0 - 22.0 * ph, py), 3.0 * (1.0 - ph) + 1.0, Color(col, 1.0 - ph))
	# mode glyph
	if kind == GDC.PORTAL_MODE:
		var mode: int = data.get("mode", 0)
		draw_icon(ci, mode, p + Vector2(0, 0), 0.32, 0.0, Color(1, 1, 1, 0.9), col, false, 0.0)
	elif kind == GDC.PORTAL_GRAVITY and font:
		var up: bool = data.get("gs", 1.0) < 0.0
		var a := PackedVector2Array([p + Vector2(-9, 0 if up else -6), p + Vector2(9, 0 if up else -6), p + Vector2(0, -12 if up else 8)])
		ci.draw_colored_polygon(a, Color.WHITE)


static func draw_saw(ci: CanvasItem, p: Vector2, r: float, rot: float, line: Color) -> void:
	var pts := PackedVector2Array()
	var teeth := 14
	for i in teeth * 2:
		var a := rot + PI * i / teeth
		var rr := r if i % 2 == 0 else r * 0.8
		pts.append(p + Vector2(cos(a), sin(a)) * rr)
	ci.draw_colored_polygon(pts, Color(0.03, 0.03, 0.05))
	outline(ci, pts, line, 2.5)
	ci.draw_arc(p, r * 0.55, rot, rot + TAU, 24, Color(line, 0.5), 2.0, true)
	ci.draw_circle(p, r * 0.18, line)


# ------------------------------------------------------------ difficulty faces

const FACE_COLORS := [Color8(0, 190, 255), Color8(0, 220, 40), Color8(255, 200, 0),
	Color8(255, 90, 0), Color8(255, 0, 200), Color8(210, 0, 0)]
const FACE_NAMES := ["Easy", "Normal", "Hard", "Harder", "Insane", "Demon"]

static func draw_face(ci: CanvasItem, c: Vector2, r: float, face: int) -> void:
	var col: Color = FACE_COLORS[clampi(face, 0, 5)]
	if face == 5:
		for s in [-1.0, 1.0]:
			var horn := PackedVector2Array([c + Vector2(s * r * 0.35, -r * 0.7), c + Vector2(s * r * 1.05, -r * 1.25), c + Vector2(s * r * 0.85, -r * 0.35)])
			fill_outline(ci, horn, Color8(255, 210, 60), OUT, 3.0)
	ci.draw_circle(c, r + 3.0, OUT)
	var pts := circle_pts(c, r, 36)
	grad_poly(ci, pts, col.lightened(0.25), col.darkened(0.2))
	ci.draw_circle(c + Vector2(-r * 0.3, -r * 0.35), r * 0.25, Color(1, 1, 1, 0.25))
	var ey := c.y - r * 0.12
	var angry := face >= 3
	for s in [-1.0, 1.0]:
		var ec := Vector2(c.x + s * r * 0.36, ey)
		ci.draw_circle(ec, r * 0.2, Color.WHITE)
		ci.draw_circle(ec + Vector2(s * -r * 0.03, r * 0.03), r * 0.1, OUT)
		if angry:
			ci.draw_line(ec + Vector2(-s * r * 0.25, -r * 0.32), ec + Vector2(s * r * 0.2, -r * 0.18), OUT, maxf(r * 0.1, 2.0))
	if face <= 1:
		ci.draw_arc(c + Vector2(0, r * 0.2), r * 0.38, 0.2, PI - 0.2, 12, OUT, maxf(r * 0.1, 2.0), true)
	elif face == 2:
		ci.draw_line(c + Vector2(-r * 0.3, r * 0.42), c + Vector2(r * 0.3, r * 0.42), OUT, maxf(r * 0.1, 2.0))
	else:
		ci.draw_arc(c + Vector2(0, r * 0.65), r * 0.32, PI + 0.3, TAU - 0.3, 12, OUT, maxf(r * 0.1, 2.0), true)
		if face >= 4:
			for i in 3:
				var tx := c.x - r * 0.2 + i * r * 0.2
				ci.draw_line(Vector2(tx, c.y + r * 0.33), Vector2(tx, c.y + r * 0.42), Color.WHITE, 2.0)


# ------------------------------------------------------------ textures

static func _pack_texture(name: String) -> ImageTexture:
	for ext in ["png", "jpg", "webp"]:
		var path := "user://pack/%s.%s" % [name, ext]
		if FileAccess.file_exists(path):
			var img := Image.load_from_file(ProjectSettings.globalize_path(path))
			if img:
				return ImageTexture.create_from_image(img)
	return null


static func bg_texture() -> ImageTexture:
	if _bg_tex:
		return _bg_tex
	_bg_tex = _pack_texture("bg")
	if _bg_tex:
		return _bg_tex
	var S := 256
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	for y in S:
		for x in S:
			var lx := x % 128
			var ly := y % 128
			var v := 0.80 + 0.10 * (1.0 - float(lx + ly) / 256.0)
			if lx < 5 or ly < 5 or lx > 122 or ly > 122:
				v = 0.66
			elif lx < 8 or ly < 8:
				v = 0.93
			# inner smaller square pattern in alternating cells
			var cell := (x / 128 + y / 128) % 2
			if cell == 1 and lx > 34 and lx < 94 and ly > 34 and ly < 94:
				v -= 0.07
				if lx < 38 or ly < 38 or lx > 90 or ly > 90:
					v = 0.70
			img.set_pixel(x, y, Color(v, v, v, 1.0))
	_bg_tex = ImageTexture.create_from_image(img)
	return _bg_tex


static func ground_texture() -> ImageTexture:
	if _ground_tex:
		return _ground_tex
	_ground_tex = _pack_texture("ground")
	if _ground_tex:
		return _ground_tex
	var S := 128
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	for y in S:
		for x in S:
			var lx := x % 64
			var ly := y % 64
			var v := 0.78
			if lx < 3 or ly < 3:
				v = 0.97
			elif lx > 60 or ly > 60:
				v = 0.55
			else:
				v = 0.86 - 0.12 * float(lx + ly) / 128.0
			img.set_pixel(x, y, Color(v, v, v, 1.0))
	_ground_tex = ImageTexture.create_from_image(img)
	return _ground_tex


# ------------------------------------------------------------ UI icons (for buttons)

static func draw_ui_icon(ci: CanvasItem, name: String, c: Vector2, s: float, col: Color) -> void:
	match name:
		"play":
			var tri := PackedVector2Array([c + Vector2(-0.32, -0.45) * s, c + Vector2(0.48, 0) * s, c + Vector2(-0.32, 0.45) * s])
			fill_outline(ci, tri, col, OUT, maxf(s * 0.07, 3.0))
		"back":
			var arr := PackedVector2Array([c + Vector2(-0.5, 0) * s, c + Vector2(0.05, -0.45) * s, c + Vector2(0.05, -0.18) * s,
				c + Vector2(0.5, -0.18) * s, c + Vector2(0.5, 0.18) * s, c + Vector2(0.05, 0.18) * s, c + Vector2(0.05, 0.45) * s])
			fill_outline(ci, arr, col, OUT, maxf(s * 0.06, 3.0))
		"next":
			var arr2 := PackedVector2Array([c + Vector2(0.5, 0) * s, c + Vector2(-0.05, -0.45) * s, c + Vector2(-0.05, -0.18) * s,
				c + Vector2(-0.5, -0.18) * s, c + Vector2(-0.5, 0.18) * s, c + Vector2(-0.05, 0.18) * s, c + Vector2(-0.05, 0.45) * s])
			fill_outline(ci, arr2, col, OUT, maxf(s * 0.06, 3.0))
		"pause":
			ci.draw_rect(Rect2(c + Vector2(-0.3, -0.35) * s, Vector2(0.2, 0.7) * s), col)
			ci.draw_rect(Rect2(c + Vector2(0.1, -0.35) * s, Vector2(0.2, 0.7) * s), col)
		"retry":
			ci.draw_arc(c, s * 0.32, -PI * 0.15, PI * 1.45, 24, OUT, s * 0.2, true)
			ci.draw_arc(c, s * 0.32, -PI * 0.15, PI * 1.45, 24, col, s * 0.12, true)
			var a := -PI * 0.15
			var tip := c + Vector2(cos(a), sin(a)) * s * 0.32
			var head := PackedVector2Array([tip + Vector2(-0.2, -0.16) * s, tip + Vector2(0.2, -0.08) * s, tip + Vector2(0.02, 0.2) * s])
			fill_outline(ci, head, col, OUT, 3.0)
		"menu":
			for i in 3:
				var r := Rect2(c + Vector2(-0.35, -0.3 + i * 0.24) * s, Vector2(0.7, 0.14) * s)
				ci.draw_rect(r.grow(3), OUT)
				ci.draw_rect(r, col)
		"gear":
			ci.draw_circle(c, s * 0.38, OUT)
			for i in 8:
				var a2 := TAU * i / 8.0
				var d := Vector2(cos(a2), sin(a2))
				ci.draw_line(c + d * s * 0.2, c + d * s * 0.46, OUT, s * 0.2)
				ci.draw_line(c + d * s * 0.2, c + d * s * 0.42, col, s * 0.12)
			ci.draw_circle(c, s * 0.3, col)
			ci.draw_circle(c, s * 0.13, OUT)
		"folder":
			var r2 := Rect2(c + Vector2(-0.42, -0.22) * s, Vector2(0.84, 0.58) * s)
			var tab := Rect2(c + Vector2(-0.42, -0.34) * s, Vector2(0.36, 0.16) * s)
			ci.draw_rect(tab.grow(3), OUT)
			ci.draw_rect(tab, col.darkened(0.15))
			ci.draw_rect(r2.grow(3), OUT)
			ci.draw_rect(r2, col)
			ci.draw_line(c + Vector2(0, -0.08) * s, c + Vector2(0, 0.24) * s, OUT, s * 0.08)
			ci.draw_line(c + Vector2(-0.16, 0.08) * s, c + Vector2(0.16, 0.08) * s, OUT, s * 0.08)
		"x":
			ci.draw_line(c + Vector2(-0.3, -0.3) * s, c + Vector2(0.3, 0.3) * s, OUT, s * 0.26)
			ci.draw_line(c + Vector2(0.3, -0.3) * s, c + Vector2(-0.3, 0.3) * s, OUT, s * 0.26)
			ci.draw_line(c + Vector2(-0.3, -0.3) * s, c + Vector2(0.3, 0.3) * s, col, s * 0.16)
			ci.draw_line(c + Vector2(0.3, -0.3) * s, c + Vector2(-0.3, 0.3) * s, col, s * 0.16)
		"cube":
			draw_icon(ci, GDC.CUBE, c, s / 80.0, 0.0, Game.p1(), Game.p2())
		"practice":
			var dia := PackedVector2Array([c + Vector2(0, -0.45) * s, c + Vector2(0.3, 0) * s, c + Vector2(0, 0.45) * s, c + Vector2(-0.3, 0) * s])
			fill_outline(ci, dia, col, OUT, 3.0)
		"dice":
			var r3 := Rect2(c - Vector2(0.36, 0.36) * s, Vector2(0.72, 0.72) * s)
			ci.draw_rect(r3.grow(3), OUT)
			ci.draw_rect(r3, col)
			for d2 in [Vector2(-0.18, -0.18), Vector2(0.18, 0.18), Vector2(0, 0), Vector2(0.18, -0.18), Vector2(-0.18, 0.18)]:
				ci.draw_circle(c + d2 * s, s * 0.06, OUT)
		"refresh":
			ci.draw_arc(c, s * 0.3, 0.3, TAU - 0.6, 24, OUT, s * 0.18, true)
			ci.draw_arc(c, s * 0.3, 0.3, TAU - 0.6, 24, col, s * 0.1, true)
			var tip2 := c + Vector2(cos(-0.6), sin(-0.6)) * s * 0.3
			var hd := PackedVector2Array([tip2 + Vector2(-0.16, -0.14) * s, tip2 + Vector2(0.16, -0.14) * s, tip2 + Vector2(0, 0.16) * s])
			fill_outline(ci, hd, col, OUT, 3.0)
		"plus":
			ci.draw_rect(Rect2(c + Vector2(-0.1, -0.38) * s, Vector2(0.2, 0.76) * s).grow(3), OUT)
			ci.draw_rect(Rect2(c + Vector2(-0.38, -0.1) * s, Vector2(0.76, 0.2) * s).grow(3), OUT)
			ci.draw_rect(Rect2(c + Vector2(-0.1, -0.38) * s, Vector2(0.2, 0.76) * s), col)
			ci.draw_rect(Rect2(c + Vector2(-0.38, -0.1) * s, Vector2(0.76, 0.2) * s), col)
