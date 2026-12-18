class_name PlayerSim
extends RefCounted
## Deterministic fixed-step player physics (240 Hz). The exact same code runs
## inside the level generator (to build a path that matches osu! timing) and
## during gameplay, so the intended input is always survivable.

const CUBE_G := 98.0
const CUBE_JUMP := 20.4
const MAX_FALL := 26.0
const ROBOT_V := 11.0
const ROBOT_BOOST := 0.22
const SHIP_UP := 62.0
const SHIP_DOWN := 52.0
const SHIP_MAX_UP := 9.0
const SHIP_MAX_DOWN := 11.0
const UFO_JUMP := 11.5
const UFO_G := 55.0
const UFO_MAX := 14.0
const BALL_G := 75.0
const BALL_PUSH := 3.0
const BALL_MAX := 22.0
const SPIDER_G := 98.0
const BUFFER := 0.1
const SNAP := 0.25
const HUGE := 1.0e9

var level: LevelData
var tick := 0
var t0 := 0.0
var x := 0.0
var y := 0.45
var vy := 0.0
var mode := 0
var gs := 1.0
var is_mini := false
var speed_idx := 1
var speed := 10.386
var lo := 0.0
var hi := HUGE
var terrain_floor := -HUGE
var on_ground := true
var hold := false
var pending := 0.0
var boost := 0.0
var dead := false
var finished := false
var mirror := false
var used := {}
var jumps := 0
var death_obj := -1
var death_wall := -1
var death_wall_ceil := false
var record := false
var events: Array = []
var _wall_out := [false]
# Cached views of the level's flat object arrays (see LevelData.o_*), refreshed
# when level.version changes. The hot loops only touch the sim's own members.
var _ver := -1
var _bk: Array = []
var _ty := PackedInt32Array()
var _kd := PackedInt32Array()
var _ox := PackedFloat64Array()
var _hx0 := PackedFloat64Array()
var _hy0 := PackedFloat64Array()
var _hx1 := PackedFloat64Array()
var _hy1 := PackedFloat64Array()
var _cx := PackedFloat64Array()
var _cy := PackedFloat64Array()
var _hr := PackedFloat64Array()
var _rm := PackedByteArray()
var _end_x := 0.0
var _wf := PackedFloat32Array()
var _wc := PackedFloat32Array()


func _sync() -> void:
	_ver = level.version
	_bk = level.buckets
	_ty = level.o_type
	_kd = level.o_kind
	_ox = level.o_x
	_hx0 = level.o_hx0
	_hy0 = level.o_hy0
	_hx1 = level.o_hx1
	_hy1 = level.o_hy1
	_cx = level.o_cx
	_cy = level.o_cy
	_hr = level.o_hr
	_rm = level.o_removed
	_end_x = level.end_x
	_wf = level.wall_floor
	_wc = level.wall_ceil


func reset_from(lvl: LevelData) -> void:
	level = lvl
	_sync()
	var s: Dictionary = lvl.start
	tick = 0
	t0 = lvl.t0
	x = 0.0
	mode = s.get("mode", GDC.CUBE)
	speed_idx = s.get("speed", 1)
	speed = GDC.SPEEDS[speed_idx]
	gs = s.get("gs", 1.0)
	is_mini = s.get("mini", false)
	lo = s.get("lo", 0.0)
	hi = s.get("hi", HUGE)
	mirror = s.get("mirror", false)
	y = lo + half()
	vy = 0.0
	terrain_floor = -HUGE
	on_ground = true
	hold = false
	pending = 0.0
	boost = 0.0
	dead = false
	finished = false
	used = {}
	jumps = 0
	death_obj = -1
	death_wall = -1
	events.clear()


## Overwrites this sim with another's state (reuse without allocating).
func copy_from(o: PlayerSim) -> void:
	level = o.level
	tick = o.tick; t0 = o.t0; x = o.x; y = o.y; vy = o.vy
	mode = o.mode; gs = o.gs; is_mini = o.is_mini
	speed_idx = o.speed_idx; speed = o.speed
	lo = o.lo; hi = o.hi; terrain_floor = o.terrain_floor
	on_ground = o.on_ground; hold = o.hold; pending = o.pending; boost = o.boost
	dead = o.dead; finished = o.finished; mirror = o.mirror
	used = o.used.duplicate()
	jumps = o.jumps
	death_obj = -1
	death_wall = -1
	events.clear()
	_ver = -1


## Index of the first input after the current time; sets hold accordingly
## (same as SimDriver.seek_inputs).
func seek(ins: Array) -> int:
	var t := time()
	var k := 0
	var held := false
	while k < ins.size() and ins[k][0] <= t:
		held = ins[k][1]
		k += 1
	hold = held
	return k


func clone() -> PlayerSim:
	var c := PlayerSim.new()
	c.level = level
	c.tick = tick; c.t0 = t0; c.x = x; c.y = y; c.vy = vy
	c.mode = mode; c.gs = gs; c.is_mini = is_mini
	c.speed_idx = speed_idx; c.speed = speed
	c.lo = lo; c.hi = hi; c.terrain_floor = terrain_floor
	c.on_ground = on_ground; c.hold = hold; c.pending = pending; c.boost = boost
	c.dead = dead; c.finished = finished; c.mirror = mirror
	c.used = used.duplicate()
	c.jumps = jumps
	c._ver = _ver; c._bk = _bk; c._ty = _ty; c._kd = _kd; c._ox = _ox
	c._hx0 = _hx0; c._hy0 = _hy0; c._hx1 = _hx1; c._hy1 = _hy1
	c._cx = _cx; c._cy = _cy; c._hr = _hr; c._rm = _rm; c._end_x = _end_x
	c._wf = _wf; c._wc = _wc
	return c


func time() -> float:
	return t0 + tick * GDC.TICK


func half() -> float:
	if mode == GDC.WAVE:
		return 0.12 if is_mini else 0.18
	return 0.27 if is_mini else 0.45


func inner_half() -> float:
	if mode == GDC.WAVE:
		return 0.08
	return 0.1 if is_mini else 0.16


func press() -> void:
	pending = BUFFER
	hold = true


func release() -> void:
	hold = false


func _event(kind: String, a = null) -> void:
	if record:
		events.append([kind, a, x, y])


func step() -> void:
	if level.version != _ver:
		_sync()
	_step()


# ---- batch runs: the whole per-tick loop stays inside this object, so many
# of them can run on worker threads without contending on the engine's
# object lock (the level must not change while they run).

## Applies the inputs due this tick; returns the new input index.
func _feed(ins: Array, k: int) -> int:
	var tn := time() + GDC.TICK
	var n := ins.size()
	while k < n and ins[k][0] <= tn:
		if ins[k][1]:
			press()
		else:
			release()
		k += 1
	return k


## Runs until t_end (or death); appends x, y, half per tick. Returns input index.
func run_record(ins: Array, k: int, t_end: float, max_ticks: int, buf: PackedFloat32Array) -> int:
	if level.version != _ver:
		_sync()
	var g := 0
	while time() < t_end and g < max_ticks:
		k = _feed(ins, k)
		_step()
		g += 1
		if dead:
			break
		buf.append(x)
		buf.append(y)
		buf.append(half())
	return k


## Runs until t_limit; records [x, y, half, on_ground, gs] from t_rec on.
## Returns true if the player died.
func run_deviant(ins: Array, k: int, t_limit: float, t_rec: float, path: Array) -> bool:
	if level.version != _ver:
		_sync()
	var g := 0
	while time() < t_limit and g < 2000:
		k = _feed(ins, k)
		_step()
		g += 1
		if dead:
			return true
		if time() >= t_rec:
			path.append([x, y, half(), on_ground, gs])
	return false


## Runs to the end of the level. Returns true if it was reached alive.
func run_to_end(ins: Array, k: int, max_ticks: int) -> bool:
	if level.version != _ver:
		_sync()
	var g := 0
	while not finished and not dead and g < max_ticks:
		k = _feed(ins, k)
		_step()
		g += 1
	return finished and not dead


func _step() -> void:
	if dead or finished:
		return
	tick += 1
	var dt := GDC.TICK
	var px := x
	x += speed * dt
	_triggers(px, x)
	_interact()
	var prev_y := y
	_move(dt)
	y += vy * dt
	_collide(prev_y)
	if pending > 0.0:
		pending -= dt
	if _end_x > 0.0 and x >= _end_x:
		finished = true


func _triggers(px: float, nx: float) -> void:
	var nb := _bk.size()
	var c0 := maxi(int(floorf(px)), 0)
	var c1 := mini(int(floorf(nx)), nb - 1)
	for c in range(c0, c1 + 1):
		for idx in _bk[c]:
			if _ty[idx] != GDC.OBJ_PORTAL or _rm[idx] != 0:
				continue
			var ox := _ox[idx]
			if ox > px and ox <= nx and not used.has(idx):
				used[idx] = true
				_apply_portal(level.objs[idx])
				_event("portal", idx)


func _apply_portal(o: LevelData.Obj) -> void:
	var d: Dictionary = o.data
	match o.kind:
		GDC.PORTAL_MODE:
			_set_mode(d["mode"])
			lo = d["lo"]
			hi = d["hi"]
		GDC.PORTAL_GRAVITY:
			if gs != d["gs"]:
				gs = d["gs"]
				vy *= 0.5
				on_ground = false
		GDC.PORTAL_SPEED:
			speed_idx = d["speed"]
			speed = GDC.SPEEDS[speed_idx]
		GDC.PORTAL_MIRROR:
			mirror = d["mirror"]
		GDC.PORTAL_SIZE:
			is_mini = d["mini"]


func _set_mode(m: int) -> void:
	if m == mode:
		return
	mode = m
	boost = 0.0
	on_ground = false
	match m:
		GDC.SHIP:
			vy *= 0.4
		GDC.UFO:
			vy *= 0.5
		GDC.BALL, GDC.SPIDER:
			vy *= 0.5


func _jump_base() -> float:
	match mode:
		GDC.SHIP:
			return 8.0
		GDC.UFO:
			return UFO_JUMP
		GDC.BALL:
			return 12.0
		GDC.ROBOT:
			return CUBE_JUMP * 0.92
	return CUBE_JUMP * (0.85 if is_mini else 1.0)


func _interact() -> void:
	var h := half()
	var x0 := x - h
	var x1 := x + h
	var y0 := y - h
	var y1 := y + h
	var nb := _bk.size()
	var c0 := maxi(int(floorf(x0)) - 1, 0)
	var c1 := mini(int(floorf(x1)) + 1, nb - 1)
	for c in range(c0, c1 + 1):
		for idx in _bk[c]:
			if _rm[idx] != 0:
				continue
			var ty := _ty[idx]
			if ty == GDC.OBJ_ORB:
				if pending <= 0.0 or used.has(idx):
					continue
				if x1 < _hx0[idx] or x0 > _hx1[idx] or y1 < _hy0[idx] or y0 > _hy1[idx]:
					continue
				used[idx] = true
				pending = 0.0
				_orb(_kd[idx])
				_event("orb", idx)
			elif ty == GDC.OBJ_PAD:
				if used.has(idx):
					continue
				if x1 < _hx0[idx] or x0 > _hx1[idx] or y1 < _hy0[idx] or y0 > _hy1[idx]:
					continue
				used[idx] = true
				_pad(_kd[idx])
				_event("pad", idx)


func _orb(kind: int) -> void:
	var base := _jump_base()
	match kind:
		GDC.ORB_YELLOW:
			vy = base * gs
		GDC.ORB_PINK:
			vy = base * 0.68 * gs
		GDC.ORB_RED:
			vy = base * 1.32 * gs
		GDC.ORB_BLUE:
			gs = -gs
			vy = -base * 0.4 * gs
		GDC.ORB_GREEN:
			gs = -gs
			vy = base * gs
		GDC.ORB_BLACK:
			vy = -base * 1.3 * gs
	on_ground = false
	boost = 0.0
	jumps += 1


func _pad(kind: int) -> void:
	match kind:
		GDC.PAD_YELLOW:
			vy = CUBE_JUMP * 1.38 * gs
		GDC.PAD_PINK:
			vy = CUBE_JUMP * 0.85 * gs
		GDC.PAD_BLUE:
			gs = -gs
			vy = -CUBE_JUMP * 0.5 * gs
	on_ground = false
	boost = 0.0


func _move(dt: float) -> void:
	var rv := vy * gs
	match mode:
		GDC.CUBE:
			if on_ground and (hold or pending > 0.0):
				rv = CUBE_JUMP * (0.85 if is_mini else 1.0)
				on_ground = false
				pending = 0.0
				jumps += 1
				_event("jump")
			rv -= CUBE_G * dt
			rv = maxf(rv, -MAX_FALL)
		GDC.ROBOT:
			if on_ground and (hold or pending > 0.0):
				rv = ROBOT_V
				boost = ROBOT_BOOST
				on_ground = false
				pending = 0.0
				jumps += 1
				_event("jump")
			if boost > 0.0 and hold:
				rv = ROBOT_V
				boost -= dt
			else:
				boost = 0.0
				rv -= CUBE_G * dt
			rv = maxf(rv, -MAX_FALL)
		GDC.SHIP:
			if hold:
				rv += SHIP_UP * dt
			else:
				rv -= SHIP_DOWN * dt
			rv = clampf(rv, -SHIP_MAX_DOWN, SHIP_MAX_UP)
		GDC.UFO:
			if pending > 0.0:
				rv = UFO_JUMP
				pending = 0.0
				on_ground = false
				jumps += 1
				_event("jump")
			else:
				rv -= UFO_G * dt
			rv = maxf(rv, -UFO_MAX)
		GDC.BALL:
			if pending > 0.0 and on_ground:
				gs = -gs
				rv = -BALL_PUSH
				on_ground = false
				pending = 0.0
				jumps += 1
				_event("jump")
			rv -= BALL_G * dt
			rv = maxf(rv, -BALL_MAX)
		GDC.WAVE:
			var s := speed * (2.0 if is_mini else 1.0)
			rv = s if hold else -s
		GDC.SPIDER:
			if pending > 0.0 and on_ground:
				_spider_flip()
				pending = 0.0
				jumps += 1
				_event("jump")
				rv = 0.0
			else:
				rv -= SPIDER_G * dt
				rv = maxf(rv, -MAX_FALL)
	vy = rv * gs


func _spider_flip() -> void:
	var h := half()
	var nb := _bk.size()
	var c0 := maxi(int(floorf(x - h)), 0)
	var c1 := mini(int(floorf(x + h)), nb - 1)
	if gs > 0.0:
		var target := hi
		for c in range(c0, c1 + 1):
			for idx in _bk[c]:
				if _ty[idx] != GDC.OBJ_BLOCK or _rm[idx] != 0:
					continue
				if x + h <= _hx0[idx] or x - h >= _hx1[idx]:
					continue
				if _hy0[idx] >= y + h - 0.01:
					target = minf(target, _hy0[idx])
		if target >= HUGE * 0.5:
			gs = -gs
			return
		y = target - h
	else:
		var target2 := maxf(lo, terrain_floor)
		for c in range(c0, c1 + 1):
			for idx in _bk[c]:
				if _ty[idx] != GDC.OBJ_BLOCK or _rm[idx] != 0:
					continue
				if x + h <= _hx0[idx] or x - h >= _hx1[idx]:
					continue
				if _hy1[idx] <= y - h + 0.01:
					target2 = maxf(target2, _hy1[idx])
		y = target2 + h
	gs = -gs
	vy = 0.0
	on_ground = true


func _collide(prev_y: float) -> void:
	var h := half()
	var was_ground := on_ground
	on_ground = false
	var floor_y := maxf(lo, terrain_floor)
	if y - h < floor_y:
		y = floor_y + h
		if vy < 0.0:
			vy = 0.0
		if gs > 0.0:
			on_ground = true
	if y + h > hi:
		y = hi - h
		if vy > 0.0:
			vy = 0.0
		if gs < 0.0:
			on_ground = true
	var x0 := x - h
	var x1 := x + h
	var flying := mode == GDC.SHIP or mode == GDC.UFO or mode == GDC.BALL or mode == GDC.WAVE or mode == GDC.SPIDER
	var nb := _bk.size()
	var c0 := maxi(int(floorf(x0)) - 1, 0)
	var c1 := mini(int(floorf(x1)) + 1, nb - 1)
	var pb := prev_y - h
	var pt := prev_y + h
	for c in range(c0, c1 + 1):
		for idx in _bk[c]:
			if _ty[idx] != GDC.OBJ_BLOCK or _rm[idx] != 0:
				continue
			var bx0 := _hx0[idx]
			var bx1 := _hx1[idx]
			var by0 := _hy0[idx]
			var by1 := _hy1[idx]
			if x1 <= bx0 or x0 >= bx1:
				continue
			if y - h >= by1 or y + h <= by0:
				continue
			if gs > 0.0 and vy <= 0.0 and pb >= by1 - SNAP:
				y = by1 + h
				vy = 0.0
				on_ground = true
			elif gs < 0.0 and vy >= 0.0 and pt <= by0 + SNAP:
				y = by0 - h
				vy = 0.0
				on_ground = true
			elif flying and vy >= 0.0 and pt <= by0 + SNAP:
				y = by0 - h
				vy = 0.0
			elif flying and vy <= 0.0 and pb >= by1 - SNAP:
				y = by1 + h
				vy = 0.0
	if on_ground and not was_ground:
		_event("land")
	# ---- deaths ----
	var ih := inner_half()
	var ix0 := x - ih
	var ix1 := x + ih
	var iy0 := y - ih
	var iy1 := y + ih
	var oy0 := y - h
	var oy1 := y + h
	for c in range(c0, c1 + 1):
		for idx in _bk[c]:
			if _rm[idx] != 0:
				continue
			match _ty[idx]:
				GDC.OBJ_BLOCK:
					if ix1 > _hx0[idx] and ix0 < _hx1[idx] and iy1 > _hy0[idx] and iy0 < _hy1[idx]:
						_die(idx)
						return
				GDC.OBJ_SPIKE, GDC.OBJ_SPIKE_SMALL:
					if x1 > _hx0[idx] and x0 < _hx1[idx] and oy1 > _hy0[idx] and oy0 < _hy1[idx]:
						_die(idx)
						return
				GDC.OBJ_SAW:
					var cx := _cx[idx]
					var cy := _cy[idx]
					var hr := _hr[idx]
					var nx := clampf(cx, x0, x1)
					var ny := clampf(cy, oy0, oy1)
					if (nx - cx) * (nx - cx) + (ny - cy) * (ny - cy) < hr * hr:
						_die(idx)
						return
	var shrink := 0.03
	var wi := _wall_hit(x0 + shrink, x1 - shrink, oy0 + shrink, oy1 - shrink)
	if wi >= 0:
		dead = true
		death_wall = wi
		death_wall_ceil = _wall_out[0]
		_event("death")


# Same as LevelData.wall_hit / wall_value_*, but on the cached arrays.
func _wall_floor_at(xq: float) -> float:
	var f := xq / LevelData.WALL_DX
	var i := int(floorf(f))
	if i < 0 or i + 1 >= _wf.size():
		return LevelData.NONE_FLOOR
	var a := _wf[i]
	var b := _wf[i + 1]
	if a <= LevelData.NONE_FLOOR * 0.5 or b <= LevelData.NONE_FLOOR * 0.5:
		var fr := f - i
		if fr < 0.001 and a > LevelData.NONE_FLOOR * 0.5:
			return a
		if fr > 0.999 and b > LevelData.NONE_FLOOR * 0.5:
			return b
		return LevelData.NONE_FLOOR
	return lerpf(a, b, f - i)


func _wall_ceil_at(xq: float) -> float:
	var f := xq / LevelData.WALL_DX
	var i := int(floorf(f))
	if i < 0 or i + 1 >= _wc.size():
		return LevelData.NONE_CEIL
	var a := _wc[i]
	var b := _wc[i + 1]
	if a >= LevelData.NONE_CEIL * 0.5 or b >= LevelData.NONE_CEIL * 0.5:
		var fr := f - i
		if fr < 0.001 and a < LevelData.NONE_CEIL * 0.5:
			return a
		if fr > 0.999 and b < LevelData.NONE_CEIL * 0.5:
			return b
		return LevelData.NONE_CEIL
	return lerpf(a, b, f - i)


func _wall_hit(x0: float, x1: float, yb: float, yt: float) -> int:
	var n := _wf.size()
	if n == 0:
		return -1
	var DX := LevelData.WALL_DX
	var i0 := int(ceilf(x0 / DX))
	var i1 := int(floorf(x1 / DX))
	if _wall_floor_at(x0) > yb:
		_wall_out[0] = false
		return clampi(int(roundf(x0 / DX)), 0, n - 1)
	if _wall_floor_at(x1) > yb:
		_wall_out[0] = false
		return clampi(int(roundf(x1 / DX)), 0, n - 1)
	if _wall_ceil_at(x0) < yt:
		_wall_out[0] = true
		return clampi(int(roundf(x0 / DX)), 0, n - 1)
	if _wall_ceil_at(x1) < yt:
		_wall_out[0] = true
		return clampi(int(roundf(x1 / DX)), 0, n - 1)
	for i in range(maxi(i0, 0), mini(i1, n - 1) + 1):
		if _wf[i] > yb:
			_wall_out[0] = false
			return i
		if _wc[i] < yt:
			_wall_out[0] = true
			return i
	return -1


func _die(idx: int) -> void:
	dead = true
	death_obj = idx
	_event("death")
