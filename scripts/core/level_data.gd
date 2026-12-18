class_name LevelData
extends RefCounted
## Generated level: objects with a per-block spatial index, lethal corridor
## walls sampled on a fixed grid, sections (for colours / camera) and notes.

const WALL_DX := 0.5
const NONE_FLOOR := -1.0e9
const NONE_CEIL := 1.0e9

class Obj:
	var type := 0
	var x := 0.0
	var y := 0.0
	var w := 1.0
	var h := 1.0
	var kind := 0
	var flip := false
	var removed := false
	var hx0 := 0.0
	var hy0 := 0.0
	var hx1 := 0.0
	var hy1 := 0.0
	var data := {}

var objs: Array = []
var buckets: Array = []
# Flat copies of what PlayerSim reads per tick. Reading fields of Obj instances
# serialises worker threads on the engine's object lock; plain packed arrays
# don't, so parallel simulations scale. Kept in sync by add() / set_removed().
var o_type := PackedInt32Array()
var o_kind := PackedInt32Array()
var o_x := PackedFloat64Array()
var o_hx0 := PackedFloat64Array()
var o_hy0 := PackedFloat64Array()
var o_hx1 := PackedFloat64Array()
var o_hy1 := PackedFloat64Array()
var o_cx := PackedFloat64Array()     # saw centre / radius
var o_cy := PackedFloat64Array()
var o_hr := PackedFloat64Array()
var o_removed := PackedByteArray()
var version := 0                     # bumped on every object change
var wall_floor := PackedFloat32Array()
var wall_ceil := PackedFloat32Array()
var sections: Array = []      # {x0, x1, t0, t1, mode, scheme, kiai, speed}
var notes: Array = []         # {t, e, hold}
var marks: Array = []         # note markers {i, x, y, t, e, hold, path}
var start := {}               # initial player state
var end_x := 0.0
var t0 := 0.0
var t_end := 0.0
var song_length := 0.0
var beat_times := PackedFloat32Array()   # for pulses
var kiai: Array = []          # [[t0,t1],...]
var gen_log := PackedStringArray()
var stats := {}
var combo_colours: Array = []  # [Color] osu! combo colours


func add(o: Obj) -> int:
	var idx := objs.size()
	objs.append(o)
	o_type.append(o.type)
	o_kind.append(o.kind)
	o_x.append(o.x)
	o_hx0.append(o.hx0)
	o_hy0.append(o.hy0)
	o_hx1.append(o.hx1)
	o_hy1.append(o.hy1)
	o_cx.append(o.data.get("cx", 0.0))
	o_cy.append(o.data.get("cy", 0.0))
	o_hr.append(o.data.get("hr", 0.0))
	o_removed.append(1 if o.removed else 0)
	version += 1
	_register(idx, o)
	return idx


func set_removed(idx: int, v: bool) -> void:
	objs[idx].removed = v
	o_removed[idx] = 1 if v else 0
	version += 1


func _register(idx: int, o: Obj) -> void:
	var c0 := maxi(int(floorf(minf(o.x, o.hx0))), 0)
	var c1 := maxi(int(floorf(maxf(o.x + o.w, o.hx1))), 0)
	if c1 >= buckets.size():
		var old := buckets.size()
		buckets.resize(c1 + 64)
		for i in range(old, buckets.size()):
			buckets[i] = []
	for c in range(c0, c1 + 1):
		buckets[c].append(idx)


func ensure_walls(n: int) -> void:
	if wall_floor.size() >= n:
		return
	var old := wall_floor.size()
	wall_floor.resize(n)
	wall_ceil.resize(n)
	for i in range(old, n):
		wall_floor[i] = NONE_FLOOR
		wall_ceil[i] = NONE_CEIL
	version += 1


# ---------- object factories ----------

static func make_block(x: float, y: float, w: float, h: float) -> Obj:
	var o := Obj.new()
	o.type = GDC.OBJ_BLOCK
	o.x = x; o.y = y; o.w = w; o.h = h
	o.hx0 = x; o.hx1 = x + w; o.hy0 = y; o.hy1 = y + h
	return o


static func make_spike(x: float, y: float, small: bool, flip: bool) -> Obj:
	var o := Obj.new()
	o.type = GDC.OBJ_SPIKE_SMALL if small else GDC.OBJ_SPIKE
	o.x = x; o.y = y; o.w = 1.0; o.h = 1.0
	o.flip = flip
	o.hx0 = x + 0.38; o.hx1 = x + 0.62
	var top := 0.3 if small else 0.6
	if flip:
		o.hy0 = y + 1.0 - top; o.hy1 = y + 0.95
	else:
		o.hy0 = y + 0.05; o.hy1 = y + top
	return o


static func make_saw(cx: float, cy: float, r: float) -> Obj:
	var o := Obj.new()
	o.type = GDC.OBJ_SAW
	o.x = cx - r; o.y = cy - r; o.w = r * 2.0; o.h = r * 2.0
	var hr := r * 0.72
	o.hx0 = cx - hr; o.hx1 = cx + hr; o.hy0 = cy - hr; o.hy1 = cy + hr
	o.data = {"cx": cx, "cy": cy, "r": r, "hr": hr}
	return o


static func make_orb(cx: float, cy: float, kind: int) -> Obj:
	var o := Obj.new()
	o.type = GDC.OBJ_ORB
	o.kind = kind
	o.x = cx - 0.5; o.y = cy - 0.5; o.w = 1.0; o.h = 1.0
	o.hx0 = cx - 0.62; o.hx1 = cx + 0.62; o.hy0 = cy - 0.62; o.hy1 = cy + 0.62
	o.data = {"cx": cx, "cy": cy}
	return o


static func make_pad(x: float, y: float, kind: int, flip: bool) -> Obj:
	var o := Obj.new()
	o.type = GDC.OBJ_PAD
	o.kind = kind
	o.flip = flip
	o.x = x; o.y = y; o.w = 1.0; o.h = 1.0
	o.hx0 = x + 0.1; o.hx1 = x + 0.9
	if flip:
		o.hy0 = y + 0.7; o.hy1 = y + 1.0
	else:
		o.hy0 = y; o.hy1 = y + 0.3
	return o


static func make_portal(x: float, cy: float, kind: int, data: Dictionary) -> Obj:
	var o := Obj.new()
	o.type = GDC.OBJ_PORTAL
	o.kind = kind
	o.x = x; o.y = cy; o.w = 0.0; o.h = 3.0
	o.hx0 = x; o.hx1 = x; o.hy0 = cy - 1.5; o.hy1 = cy + 1.5
	o.data = data
	return o


# ---------- queries ----------

func wall_value_floor(x: float) -> float:
	var f := x / WALL_DX
	var i := int(floorf(f))
	if i < 0 or i + 1 >= wall_floor.size():
		return NONE_FLOOR
	var a := wall_floor[i]
	var b := wall_floor[i + 1]
	if a <= NONE_FLOOR * 0.5 or b <= NONE_FLOOR * 0.5:
		var fr := f - i
		if fr < 0.001 and a > NONE_FLOOR * 0.5:
			return a
		if fr > 0.999 and b > NONE_FLOOR * 0.5:
			return b
		return NONE_FLOOR
	return lerpf(a, b, f - i)


func wall_value_ceil(x: float) -> float:
	var f := x / WALL_DX
	var i := int(floorf(f))
	if i < 0 or i + 1 >= wall_ceil.size():
		return NONE_CEIL
	var a := wall_ceil[i]
	var b := wall_ceil[i + 1]
	if a >= NONE_CEIL * 0.5 or b >= NONE_CEIL * 0.5:
		var fr := f - i
		if fr < 0.001 and a < NONE_CEIL * 0.5:
			return a
		if fr > 0.999 and b < NONE_CEIL * 0.5:
			return b
		return NONE_CEIL
	return lerpf(a, b, f - i)


## Returns sample index of the wall touched by box, or -1. Sets ceil flag in out[0].
func wall_hit(x0: float, x1: float, yb: float, yt: float, out: Array) -> int:
	var n := wall_floor.size()
	if n == 0:
		return -1
	var i0 := int(ceilf(x0 / WALL_DX))
	var i1 := int(floorf(x1 / WALL_DX))
	# endpoints
	var v := wall_value_floor(x0)
	if v > yb:
		out[0] = false
		return clampi(int(roundf(x0 / WALL_DX)), 0, n - 1)
	v = wall_value_floor(x1)
	if v > yb:
		out[0] = false
		return clampi(int(roundf(x1 / WALL_DX)), 0, n - 1)
	v = wall_value_ceil(x0)
	if v < yt:
		out[0] = true
		return clampi(int(roundf(x0 / WALL_DX)), 0, n - 1)
	v = wall_value_ceil(x1)
	if v < yt:
		out[0] = true
		return clampi(int(roundf(x1 / WALL_DX)), 0, n - 1)
	for i in range(maxi(i0, 0), mini(i1, n - 1) + 1):
		if wall_floor[i] > yb:
			out[0] = false
			return i
		if wall_ceil[i] < yt:
			out[0] = true
			return i
	return -1


# ---------- disk cache ----------

func save(path: String) -> void:
	var o: Array = []
	for ob in objs:
		if ob.removed:
			continue
		o.append([ob.type, ob.x, ob.y, ob.w, ob.h, ob.kind, ob.flip, ob.hx0, ob.hy0, ob.hx1, ob.hy1, ob.data])
	var d := {
		"objs": o, "wf": wall_floor, "wc": wall_ceil, "sections": sections, "notes": notes,
		"marks": marks, "start": start, "end_x": end_x, "t0": t0, "t_end": t_end,
		"song_length": song_length, "beats": beat_times, "kiai": kiai, "log": gen_log, "stats": stats, "cc": combo_colours,
	}
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_var(d)


static func load_from(path: String) -> LevelData:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var d = f.get_var()
	if not (d is Dictionary) or not d.has("objs"):
		return null
	var l := LevelData.new()
	for a in d["objs"]:
		var ob := Obj.new()
		ob.type = a[0]; ob.x = a[1]; ob.y = a[2]; ob.w = a[3]; ob.h = a[4]; ob.kind = a[5]
		ob.flip = a[6]; ob.hx0 = a[7]; ob.hy0 = a[8]; ob.hx1 = a[9]; ob.hy1 = a[10]; ob.data = a[11]
		l.add(ob)
	l.wall_floor = d["wf"]
	l.wall_ceil = d["wc"]
	l.version += 1
	l.sections = d["sections"]
	l.notes = d["notes"]
	l.marks = d["marks"]
	l.start = d["start"]
	l.end_x = d["end_x"]
	l.t0 = d["t0"]
	l.t_end = d["t_end"]
	l.song_length = d["song_length"]
	l.beat_times = d["beats"]
	l.kiai = d["kiai"]
	l.gen_log = d["log"]
	l.stats = d["stats"]
	l.combo_colours = d.get("cc", [])
	return l


func section_at(x: float) -> Dictionary:
	if sections.is_empty():
		return {}
	var lo := 0
	var hi := sections.size() - 1
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		if sections[mid]["x0"] <= x:
			lo = mid
		else:
			hi = mid - 1
	return sections[lo]


func is_kiai(t: float) -> bool:
	for k in kiai:
		if t >= k[0] and t < k[1]:
			return true
	return false
