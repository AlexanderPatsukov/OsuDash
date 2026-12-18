class_name LevelRenderer
extends Node2D
## Draws the level: static chunks (blocks, spikes, walls, pads) and a dynamic
## layer for animated objects (orbs, portals, saws, end wall).

const CHUNK := 24.0

var level: LevelData
var chunks: Array = []
var dyn: DynLayer
var line_color := Color.WHITE
var obj_color := Color.WHITE


class Chunk extends Node2D:
	var level: LevelData
	var x0 := 0.0
	var x1 := 0.0
	var line := Color.WHITE

	func _draw() -> void:
		_draw_walls()
		var seen := {}
		var c0 := maxi(int(floorf(x0)) - 1, 0)
		var c1 := mini(int(ceilf(x1)) + 1, level.buckets.size() - 1)
		for c in range(c0, c1 + 1):
			for idx in level.buckets[c]:
				if seen.has(idx):
					continue
				seen[idx] = true
				var o: LevelData.Obj = level.objs[idx]
				if o.removed:
					continue
				match o.type:
					GDC.OBJ_BLOCK:
						var bx0 := maxf(o.x, x0)
						var bx1 := minf(o.x + o.w, x1)
						if bx1 <= bx0:
							continue
						var p0 := GDC.w2s(bx0, o.y + o.h)
						var p1 := GDC.w2s(bx1, o.y)
						var r := Rect2(p0, p1 - p0)
						var left := o.x >= x0 - 0.001 and o.x < x1
						var right := o.x + o.w <= x1 + 0.001 and o.x + o.w > x0
						GDDraw.draw_block_rect(self, r, line, left, right, true, o.y > 0.01)
					GDC.OBJ_SPIKE, GDC.OBJ_SPIKE_SMALL:
						if o.x < x0 or o.x >= x1:
							continue
						GDDraw.draw_spike(self, o.x, o.y, o.type == GDC.OBJ_SPIKE_SMALL, o.flip, line)
					GDC.OBJ_PAD:
						if o.x < x0 or o.x >= x1:
							continue
						GDDraw.draw_pad(self, o.x, o.y, o.kind, o.flip, 0.0)

	func _draw_walls() -> void:
		var DX := LevelData.WALL_DX
		var i0 := maxi(int(floorf(x0 / DX)) - 1, 0)
		var i1 := mini(int(ceilf(x1 / DX)) + 1, level.wall_floor.size() - 1)
		if i1 <= i0:
			return
		_wall_runs(level.wall_floor, i0, i1, false)
		_wall_runs(level.wall_ceil, i0, i1, true)

	func _wall_runs(arr: PackedFloat32Array, i0: int, i1: int, is_ceil: bool) -> void:
		var DX := LevelData.WALL_DX
		var run := PackedVector2Array()
		for i in range(i0, i1 + 2):
			var valid := i <= i1 and (arr[i] < LevelData.NONE_CEIL * 0.5 if is_ceil else arr[i] > LevelData.NONE_FLOOR * 0.5)
			if valid:
				run.append(GDC.w2s(i * DX, arr[i]))
			elif run.size() > 0:
				_emit_wall(run, is_ceil)
				run = PackedVector2Array()

	func _emit_wall(run: PackedVector2Array, is_ceil: bool) -> void:
		if run.size() < 2:
			return
		var B := GDC.BLOCK
		var dir := -1.0 if is_ceil else 1.0      # screen-space direction into the wall
		var far := 40.0 * B * dir
		var n := run.size()
		# body, tinted by the section colour
		var poly := run.duplicate()
		poly.append(Vector2(run[n - 1].x, run[n - 1].y + far))
		poly.append(Vector2(run[0].x, run[0].y + far))
		var mid_x := (run[0].x + run[n - 1].x) * 0.5 / B
		draw_colored_polygon(poly, _fill_color(mid_x))
		if GDDraw.low_detail:
			draw_polyline(run, line, 3.0)
			return
		# soft glow just outside the edge (into the air)
		var glow_pts := run.duplicate()
		var glow_cols := PackedColorArray()
		for p in run:
			glow_cols.append(Color(line, 0.0))
		for k in range(n - 1, -1, -1):
			glow_pts.append(run[k])
			glow_cols.append(Color(line, 0.0))
		for k in n:
			glow_pts[k] = run[k] - Vector2(0, dir * B * 0.45)
		for k in range(n, 2 * n):
			glow_cols[k] = Color(line, 0.16)
		draw_polygon(glow_pts, glow_cols)
		# inner contour layers + block seams: reads as a structure built from blocks
		for layer in [1, 2, 3]:
			var off := dir * B * float(layer)
			var inner := PackedVector2Array()
			for p in run:
				inner.append(p + Vector2(0, off))
			draw_polyline(inner, Color(line, 0.16 / float(layer)), 2.0, true)
		var x_first := ceilf(run[0].x / B) * B
		var k2 := 0
		var x := x_first
		while x < run[n - 1].x:
			while k2 < n - 2 and run[k2 + 1].x < x:
				k2 += 1
			var fr := clampf((x - run[k2].x) / maxf(run[k2 + 1].x - run[k2].x, 0.001), 0.0, 1.0)
			var y := lerpf(run[k2].y, run[k2 + 1].y, fr)
			draw_line(Vector2(x, y + dir * 6.0), Vector2(x, y + dir * B), Color(line, 0.10), 2.0)
			x += B
		# edge highlight
		var inner0 := PackedVector2Array()
		for p in run:
			inner0.append(p + Vector2(0, dir * 7.0))
		draw_polyline(inner0, Color(line, 0.3), 3.0, true)
		draw_polyline(run, line, 3.0, true)

	func _fill_color(x: float) -> Color:
		var sec := level.section_at(x)
		if sec.is_empty():
			return Color(0.02, 0.02, 0.05)
		var bgc: Color = GDC.SCHEMES[sec["scheme"]][0]
		return Color(0.02, 0.02, 0.05).lerp(bgc.darkened(0.6), 0.25)


class DynLayer extends Node2D:
	var level: LevelData
	var view_x0 := 0.0
	var view_x1 := 0.0
	var time := 0.0
	var pulse := 0.0
	var used := {}
	var line := Color.WHITE

	func _draw() -> void:
		var seen := {}
		var c0 := maxi(int(floorf(view_x0)) - 2, 0)
		var c1 := mini(int(ceilf(view_x1)) + 2, level.buckets.size() - 1)
		var font := GDUI.font()
		for c in range(c0, c1 + 1):
			for idx in level.buckets[c]:
				if seen.has(idx):
					continue
				seen[idx] = true
				var o: LevelData.Obj = level.objs[idx]
				if o.removed:
					continue
				match o.type:
					GDC.OBJ_ORB:
						GDDraw.draw_orb(self, GDC.w2s(o.data["cx"], o.data["cy"]), o.kind, pulse, time, used.has(idx))
					GDC.OBJ_PORTAL:
						GDDraw.draw_portal(self, GDC.w2s(o.x, o.y), o.kind, o.data, time, pulse, font)
					GDC.OBJ_SAW:
						GDDraw.draw_saw(self, GDC.w2s(o.data["cx"], o.data["cy"]), o.data["r"] * GDC.BLOCK, time * 4.0, line)
		# end wall
		if level.end_x < view_x1 + 2.0:
			var ex := level.end_x * GDC.BLOCK
			for i in 6:
				var w := 6.0 + i * 14.0
				draw_rect(Rect2(ex - w * 0.5, -40.0 * GDC.BLOCK, w, 80.0 * GDC.BLOCK), Color(1, 1, 1, 0.12))
			draw_rect(Rect2(ex - 3.0, -40.0 * GDC.BLOCK, 6.0, 80.0 * GDC.BLOCK), Color(1, 1, 1, 0.9))


## osu!-style hit circles / slider bodies placed exactly where the player
## will be when each note has to be pressed (combo colours + numbers).
class MarkLayer extends Node2D:
	const DEFAULT_COLOURS := [Color8(255, 192, 0), Color8(0, 202, 0), Color8(18, 124, 255), Color8(242, 24, 57)]
	var marks: Array = []
	var notes: Array = []
	var colours: Array = []
	var results := PackedInt32Array()
	var view_x0 := 0.0
	var view_x1 := 0.0
	var time := 0.0
	var preempt := 0.8

	func setup(l: LevelData) -> void:
		marks = l.marks
		notes = l.notes
		colours = l.combo_colours if not l.combo_colours.is_empty() else DEFAULT_COLOURS
		# a mark that sits on an orb only gets the approach ring (the orb is the target)
		for m in marks:
			var c := int(m["x"])
			for cx in range(c - 1, c + 2):
				if cx < 0 or cx >= l.buckets.size():
					continue
				for idx in l.buckets[cx]:
					var o: LevelData.Obj = l.objs[idx]
					if o.type == GDC.OBJ_ORB and not o.removed:
						if Vector2(o.data["cx"] - m["x"], o.data["cy"] - m["y"]).length() < 0.8:
							m["orb"] = true

	func _first_visible(x: float) -> int:
		var lo := 0
		var hi := marks.size()
		while lo < hi:
			var mid := (lo + hi) >> 1
			if marks[mid]["x"] < x:
				lo = mid + 1
			else:
				hi = mid
		return lo

	func _draw() -> void:
		var B := GDC.BLOCK
		var r := B * 0.42
		var font := GDUI.font()
		var flip := get_global_transform().x.x < 0.0
		var i := _first_visible(view_x0 - 20.0)
		while i < marks.size():
			var m: Dictionary = marks[i]
			i += 1
			var mx: float = m["x"]
			if mx > view_x1 + 1.0:
				break
			var t: float = m["t"]
			var dt := t - time
			if dt > preempt:
				continue
			var ni: int = m["i"]
			var res := results[ni] if ni < results.size() else -1
			if res == 0:
				continue
			var nd: Dictionary = notes[ni] if ni < notes.size() else {}
			var col: Color = colours[int(nd.get("cc", 0)) % colours.size()]
			var end_t: float = m["e"] if m["hold"] else t
			var fade_in := clampf((preempt - dt) / (preempt * 0.35), 0.0, 1.0)
			var a := fade_in
			var sc := 1.0
			if time > end_t:
				var k := (time - end_t) / 0.22
				if res == -1 or k >= 1.0:
					continue
				a *= 1.0 - k
				sc = 1.0 + 0.5 * k
			var p := GDC.w2s(mx, m["y"])
			var on_orb: bool = m.get("orb", false)
			if m["hold"]:
				var pts := PackedVector2Array()
				for v in m["path"]:
					pts.append(GDC.w2s(v.x, v.y))
				if pts.size() >= 2:
					var ba := a if time <= end_t else a * 0.6
					draw_polyline(pts, Color(1, 1, 1, 0.7 * ba), r * 1.6, true)
					draw_polyline(pts, Color(col.darkened(0.55), 0.75 * ba), r * 1.35, true)
					draw_polyline(pts, Color(col.darkened(0.25), 0.3 * ba), r * 0.75, true)
					var pe := pts[pts.size() - 1]
					draw_circle(pe, r * 0.8, Color(col.darkened(0.3), 0.8 * ba))
					draw_circle(pe, r * 0.8, Color(1, 1, 1, 0.85 * ba), false, 3.0, true)
					# slider ball: follows the path while holding
					if time > t and time <= end_t and res != -1:
						var k2 := clampf((time - t) / maxf(end_t - t, 0.001), 0.0, 1.0)
						var bp := pts[clampi(int(k2 * (pts.size() - 1)), 0, pts.size() - 1)]
						draw_circle(bp, r * 1.25, Color(1, 1, 1, 0.5), false, 3.0, true)
			if not on_orb and (time <= t or res != -1):
				draw_circle(p, r * sc * 1.08, Color(0, 0, 0, 0.35 * a))
				draw_circle(p, r * sc, Color(col, 0.85 * a))
				draw_circle(p, r * sc * 0.72, Color(col.lightened(0.25), 0.35 * a))
				draw_circle(p, r * sc, Color(1, 1, 1, 0.95 * a), false, 4.0, true)
				if time <= t:
					var txt := str(int(nd.get("cn", 1)))
					var fs := 24
					var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
					draw_set_transform(p, 0.0, Vector2(-1.0 if flip else 1.0, 1.0))
					GDDraw.text_outline(self, font, Vector2(-tw * 0.5, fs * 0.36), txt, fs, Color(1, 1, 1, a))
					draw_set_transform(Vector2.ZERO)
			if dt > 0.0:
				var ar := r * (1.0 + 2.6 * dt / preempt)
				if on_orb:
					ar += B * 0.12
				draw_circle(p, ar, Color(col.lightened(0.35), 0.9 * fade_in), false, 4.0, true)


var marks_layer: MarkLayer


func setup(l: LevelData) -> void:
	level = l
	var n := int(ceilf((level.end_x + 60.0) / CHUNK))
	for i in n:
		var c := Chunk.new()
		c.level = level
		c.x0 = i * CHUNK
		c.x1 = (i + 1) * CHUNK
		c.visible = false
		add_child(c)
		chunks.append(c)
	dyn = DynLayer.new()
	dyn.level = level
	add_child(dyn)
	marks_layer = MarkLayer.new()
	marks_layer.setup(level)
	add_child(marks_layer)


func set_line_color(c: Color) -> void:
	if c.is_equal_approx(line_color):
		return
	line_color = c
	for ch in chunks:
		ch.line = c
		if ch.visible:
			ch.queue_redraw()
	dyn.line = c


func refresh_all() -> void:
	for ch in chunks:
		ch.queue_redraw()


func update_view(x0: float, x1: float, t: float, pulse: float, used: Dictionary) -> void:
	for i in chunks.size():
		var ch: Chunk = chunks[i]
		var vis := ch.x1 >= x0 - 2.0 and ch.x0 <= x1 + 2.0
		if vis != ch.visible:
			ch.visible = vis
	dyn.view_x0 = x0
	dyn.view_x1 = x1
	dyn.time = t
	dyn.pulse = pulse
	dyn.used = used
	dyn.queue_redraw()
	if marks_layer.visible:
		marks_layer.view_x0 = x0
		marks_layer.view_x1 = x1
		marks_layer.time = t
		marks_layer.queue_redraw()
