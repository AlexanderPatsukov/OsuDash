class_name LevelGenerator
extends RefCounted
## Converts an osu! beatmap into a Geometry Dash level.
##
## Every osu! object becomes a press at its exact time; sliders / spinners /
## mania holds keep the button held until their end. The map is cut into
## sections, each gets a gamemode (cube, ship, ball, ufo, wave, robot, spider),
## speed, gravity, size and mirror state. For each section the player is
## simulated with the intended input (same physics as gameplay), plus a few
## "human" variants (early / late presses, short / long taps). Geometry is then
## built around that envelope: the intended path is always clear, while not
## pressing (or pressing at the wrong time) runs into spikes / walls.
##
## Enforcement: for every note a "missed it" player is simulated; wherever that
## player leaves the envelope of acceptable paths a visible hazard is placed on
## its path (spike on the surface it stays on, or a saw in the air). The same is
## done for extra presses in pauses and early slider releases. A section whose
## mode cannot enforce its notes is regenerated with another mode.

const GEN_VERSION := 5    # bump when generation changes (invalidates level cache)
const MAX_LEVEL := 4
const LEAD_IN := 2.2
const END_PAD := 1.6
const HUGE := 1.0e9
const TERRAIN_MODES := [GDC.CUBE, GDC.ROBOT]

var bm: OsuBeatmap
var level: LevelData
var rng := RandomNumberGenerator.new()
var notes: Array = []
var intended: Array = []
var secs: Array = []
var tol := 0.045
var tap_len := 0.07
var progress := 0.0
var abort := false          # set from another thread to stop early
var prof := {}              # phase -> microseconds (generation profile)
var threads := OS.get_environment("GEN_THREADS") != "0"   # run independent simulations on the worker pool
var _input_cache := {}

# terrain state (cube / robot platforms)
var terrain_F := 0
var prev_terrain := false
var run_x := 0.0
var run_L := 0
var terrain_end_x := HUGE
var runs: Array = []          # closed runs [xs, xe, L]
var pad_cells := {}
var vdrvs: Array = []
var recent_modes: Array = []
var isnaps: Array = []        # intended driver snapshots of the current section attempt
var mark_ptr := 0
var hold_mark := -1
var vr_kept_last := 0
var enforce_stats := {"miss": 0, "miss_ok": 0, "extra": 0, "extra_ok": 0, "release": 0, "release_ok": 0}


class Envelope:
	const BIN := 0.25
	var x0 := 0.0
	var n := 0
	var bot := PackedFloat32Array()
	var top := PackedFloat32Array()

	func _init(xs: float, xe: float) -> void:
		x0 = xs
		n = int(ceilf((xe - xs) / BIN)) + 4
		bot.resize(n)
		top.resize(n)
		bot.fill(1.0e9)
		top.fill(-1.0e9)

	func add(x: float, y: float, h: float) -> void:
		var b0 := maxi(int(floorf((x - h - x0) / BIN)), 0)
		var b1 := mini(int(floorf((x + h - x0) / BIN)), n - 1)
		var yb := y - h
		var yt := y + h
		for b in range(b0, b1 + 1):
			if yb < bot[b]:
				bot[b] = yb
			if yt > top[b]:
				top[b] = yt

	func min_bot(xa: float, xb: float) -> float:
		var b0 := maxi(int(floorf((xa - x0) / BIN)), 0)
		var b1 := mini(int(floorf((xb - x0) / BIN)), n - 1)
		var m := 1.0e9
		for b in range(b0, b1 + 1):
			m = minf(m, bot[b])
		return m

	func max_top(xa: float, xb: float) -> float:
		var b0 := maxi(int(floorf((xa - x0) / BIN)), 0)
		var b1 := mini(int(floorf((xb - x0) / BIN)), n - 1)
		var m := -1.0e9
		for b in range(b0, b1 + 1):
			m = maxf(m, top[b])
		return m


func generate(beatmap: OsuBeatmap, opts: Dictionary = {}) -> LevelData:
	bm = beatmap
	tol = opts.get("tolerance", 0.045)
	var seed_v: int = opts.get("seed", 0)
	rng.seed = hash("%s|%s|%s|%d|%d" % [bm.artist, bm.title, bm.version, bm.objects.size(), seed_v])
	level = LevelData.new()
	_build_notes()
	if notes.is_empty():
		return null
	level.t0 = notes[0]["t"] - LEAD_IN
	level.t_end = notes[notes.size() - 1]["e"] + END_PAD
	level.notes = notes
	level.combo_colours = bm.combo_colours.duplicate()
	level.kiai = bm.kiai_ranges()
	level.beat_times = bm.beat_times(level.t0, level.t_end)
	intended = build_inputs(0.0, tap_len)
	_plan_sections()
	progress = 0.05
	_generate_all()
	if abort:
		return null
	progress = 0.88
	_verify()
	progress = 1.0
	return level


# ------------------------------------------------------------------ notes

func _build_notes() -> void:
	notes.clear()
	var cn := 0
	var cc := 0
	var force_nc := true
	for o in bm.objects:
		var t: float = o["t"] / 1000.0
		var e: float = o["end"] / 1000.0
		var hold: bool = o["type"] != OsuBeatmap.CIRCLE and e - t >= 0.1
		if not notes.is_empty() and absf(t - notes[notes.size() - 1]["t"]) < 0.012:
			var last: Dictionary = notes[notes.size() - 1]
			if hold:
				last["hold"] = true
				last["e"] = maxf(last["e"], e)
			continue
		# osu! combo numbering (new combo flag, spinners always start one)
		var spin: bool = o["type"] == OsuBeatmap.SPINNER
		if force_nc or o.get("nc", false) or spin or cn >= 99:
			if not notes.is_empty():
				cc += 1
			cn = 0
		cn += 1
		force_nc = spin
		notes.append({"t": t, "e": e if hold else t, "hold": hold, "kind": o["type"], "cn": cn, "cc": cc})
	for i in range(notes.size() - 1):
		var a: Dictionary = notes[i]
		var nt: float = notes[i + 1]["t"]
		if a["hold"] and a["e"] > nt - 0.03:
			a["e"] = nt - 0.03
			if a["e"] - a["t"] < 0.08:
				a["hold"] = false
				a["e"] = a["t"]


## Parses the beatmap and returns [bm, level], using the on-disk level cache.
## Safe to call from a worker thread.
static func load_or_generate(path: String, tol: float, seed_v: int, g: LevelGenerator) -> Array:
	var b := OsuParser.parse_file(path)
	var l: LevelData = null
	if b != null and b.objects.size() > 0:
		var cache_path := "user://levels/%s.lvl" % ("%s|%s|%.3f|%d|%d" % [path, FileAccess.get_md5(path), tol, seed_v, GEN_VERSION]).md5_text()
		l = LevelData.load_from(cache_path)
		if l == null:
			l = g.generate(b, {"tolerance": tol, "seed": seed_v})
			if l != null:
				l.save(cache_path)
	return [b, l]


func build_inputs(shift: float, tl: float) -> Array:
	var key := "%.4f|%.4f" % [shift, tl]
	if _input_cache.has(key):
		return _input_cache[key]
	var res := make_inputs(notes, shift, tl)
	_input_cache[key] = res
	return res


## Intended input for a note list: press at each note, hold sliders to their end.
static func make_inputs(note_list: Array, shift: float, tl: float) -> Array:
	var res: Array = []
	var n := note_list.size()
	for i in n:
		var nn: Dictionary = note_list[i]
		var tp: float = nn["t"] + shift
		var tr: float = (nn["e"] if nn["hold"] else nn["t"] + tl) + shift
		if i + 1 < n:
			tr = minf(tr, note_list[i + 1]["t"] + shift - 0.008)
		tr = maxf(tr, tp + 0.004)
		res.append([tp, true])
		res.append([tr, false])
	return res


# ------------------------------------------------------------------ planning

## Note pattern class: 0 tap, 1 stream, 2 hold (slider / spinner)
func _note_class(i: int) -> int:
	var nn: Dictionary = notes[i]
	if nn["hold"] and nn["e"] - nn["t"] >= 0.25:
		return 2
	var gp: float = notes[i]["t"] - notes[i - 1]["t"] if i > 0 else 9.0
	var gn: float = notes[i + 1]["t"] - notes[i]["t"] if i + 1 < notes.size() else 9.0
	if gp < 0.16 or gn < 0.16:
		return 1
	return 0


func _window_class(i: int) -> int:
	var cnt := [0, 0, 0]
	for j in range(i, mini(i + 6, notes.size())):
		cnt[_note_class(j)] += 1
	if cnt[2] >= 2:
		return 2
	if cnt[1] >= 3:
		return 1
	return 0


func _plan_sections() -> void:
	secs.clear()
	var n := notes.size()
	var i := 0
	while i < n:
		var i0 := i
		var cls := _window_class(i0)
		var min_len := rng.randf_range(3.0, 5.0)
		var max_len := rng.randf_range(9.0, 14.0)
		var j := i
		while j + 1 < n:
			var gap: float = notes[j + 1]["t"] - notes[j]["e"]
			var dur: float = notes[j]["e"] - notes[i0]["t"]
			if gap > 2.5 and dur > 1.0:
				break
			if dur >= min_len and gap >= 0.15 and _window_class(j + 1) != cls:
				break
			if dur >= max_len and gap >= 0.3:
				break
			if dur >= max_len * 1.25 and gap >= 0.17:
				break
			if dur >= max_len * 1.6 and gap >= 0.09:
				break
			j += 1
		secs.append({"i0": i0, "i1": j, "cls": cls})
		i = j + 1
	for k in secs.size():
		var s: Dictionary = secs[k]
		if k == 0:
			s["t0"] = level.t0
		else:
			var prev_e: float = notes[secs[k - 1]["i1"]]["e"]
			var nt: float = notes[s["i0"]]["t"]
			var gap := nt - prev_e
			s["t0"] = maxf(prev_e + minf(0.15, gap * 0.3), nt - minf(0.7, gap * 0.55))
	for k in secs.size():
		secs[k]["t1"] = secs[k + 1]["t0"] if k + 1 < secs.size() else level.t_end

	var prev_scheme := -1
	var prev_kiai := false
	var mirror := false
	for k in secs.size():
		var s: Dictionary = secs[k]
		_analyze(s)
		# mirror
		if k > 0 and ((s["kiai"] != prev_kiai and rng.randf() < 0.6) or rng.randf() < 0.08):
			mirror = not mirror
		s["mirror"] = mirror
		prev_kiai = s["kiai"]
		# colour scheme
		var sc := rng.randi_range(0, GDC.SCHEMES.size() - 1)
		if sc == prev_scheme:
			sc = (sc + 1 + rng.randi_range(0, GDC.SCHEMES.size() - 2)) % GDC.SCHEMES.size()
		if k == 0:
			sc = 0
		s["scheme"] = sc
		prev_scheme = sc


func _analyze(s: Dictionary) -> void:
	var i0: int = s["i0"]
	var i1: int = s["i1"]
	var cnt := i1 - i0 + 1
	var min_press := 99.0
	var min_free := 99.0
	var hold_t := 0.0
	var long_hold := false
	var streams := 0
	for i in range(i0, i1 + 1):
		var nn: Dictionary = notes[i]
		if nn["hold"]:
			hold_t += nn["e"] - nn["t"]
			if nn["e"] - nn["t"] >= 0.28:
				long_hold = true
		if i < i1:
			var dp: float = notes[i + 1]["t"] - nn["t"]
			min_press = minf(min_press, dp)
			if dp < 0.17:
				streams += 1
			min_free = minf(min_free, notes[i + 1]["t"] - nn["e"])
	var dur := maxf(notes[i1]["e"] - notes[i0]["t"], 0.5)
	s["cnt"] = cnt
	s["dur"] = dur
	s["nps"] = cnt / dur
	s["min_press"] = min_press
	s["min_free"] = min_free
	s["hold_ratio"] = hold_t / dur
	s["long_hold"] = long_hold
	s["stream_ratio"] = float(streams) / maxf(cnt - 1, 1)
	s["kiai"] = level.is_kiai(notes[i0]["t"] + dur * 0.5)


## Ordered list of gamemodes to try for a section (best guess first).
func _mode_candidates(s: Dictionary, prev: int, k: int) -> Array:
	var w := {}
	var cls: int = s["cls"]
	var cube_ok: bool = s["min_free"] >= 0.14
	var robot_ok: bool = s["min_free"] >= 0.16
	var tap_ok: bool = s["hold_ratio"] < 0.12       # holds barely matter there
	var hold_dom: bool = s["hold_ratio"] >= 0.3     # ship / wave only when you really hold
	match cls:
		2:
			if hold_dom:
				w[GDC.SHIP] = 3.0
				w[GDC.WAVE] = 1.6
			if robot_ok:
				w[GDC.ROBOT] = 2.2 if hold_dom else 3.0
			if cube_ok:
				w[GDC.CUBE] = 2.0 if hold_dom else 3.0
		1:
			w[GDC.UFO] = 3.0
			if s["min_press"] >= 0.09:
				w[GDC.SPIDER] = 1.6
			if cube_ok:
				w[GDC.CUBE] = 1.2
			if hold_dom:
				w[GDC.WAVE] = 2.0 * s["hold_ratio"]
		_:
			if cube_ok:
				w[GDC.CUBE] = 3.0
			if robot_ok:
				w[GDC.ROBOT] = 1.4
			if tap_ok:
				w[GDC.UFO] = 1.2
				if s["min_press"] >= 0.22:
					w[GDC.BALL] = 2.0
				if s["min_press"] >= 0.09:
					w[GDC.SPIDER] = 1.3
	if w.is_empty():
		w[GDC.UFO] = 1.0
		if s["min_free"] >= 0.1:
			w[GDC.CUBE] = 1.0
	var out: Array = []
	if k == 0:
		for m in [GDC.CUBE, GDC.ROBOT, GDC.UFO]:
			if w.has(m):
				out.append(m)
				w.erase(m)
				break
	elif s["dur"] < 2.0 and prev >= 0 and w.get(prev, 0.0) > 0.0:
		out.append(prev)
		w.erase(prev)
	if w.has(prev) and w.size() > 1:
		w[prev] = w[prev] * 0.1
	for m in recent_modes:
		if w.has(m) and m != prev and w.size() > 2:
			w[m] = w[m] * 0.4
	# weighted random order of the rest
	while not w.is_empty() and out.size() < 3:
		var total := 0.0
		for key in w:
			total += w[key]
		var pick: int = w.keys()[0]
		var r := rng.randf() * total
		for key in w:
			r -= w[key]
			if r <= 0.0:
				pick = key
				break
		out.append(pick)
		w.erase(pick)
	return out


## Mode-dependent section parameters (speed, gravity, size, corridor height).
func _setup_mode(s: Dictionary, m: int, k: int) -> void:
	s["mode"] = m
	var sp := 1
	if s["nps"] > 3.2:
		sp = 2
	if s["nps"] > 5.5:
		sp = 3
	if s["nps"] < 1.3 and rng.randf() < 0.5:
		sp = 0
	if m == GDC.BALL and sp > 2:
		sp = 2
	if k == 0:
		sp = clampi(sp, 0, 2)
	s["speed"] = sp
	var gsv := 1.0
	if (m == GDC.SHIP or m == GDC.UFO or m == GDC.WAVE) and k > 0 and rng.randf() < 0.3:
		gsv = -1.0
	s["gs"] = gsv
	var mini_v := false
	if k > 0:
		if m == GDC.WAVE:
			mini_v = rng.randf() < 0.4
		elif m == GDC.SHIP or m == GDC.UFO or m == GDC.BALL:
			mini_v = rng.randf() < 0.15
	s["mini"] = mini_v
	if m == GDC.BALL:
		var tmax: float = 0.85 * s["min_press"] - 0.02
		var d := 3.0 * tmax + 37.5 * tmax * tmax
		s["H"] = clampf(floorf(d + 0.9), 3.0, 7.0)
	elif m == GDC.SPIDER:
		s["H"] = float(rng.randi_range(4, 7))
	else:
		s["H"] = 10.0
	if k == 0:
		s["gs"] = 1.0
		s["mini"] = false
		s["mirror"] = false


# ------------------------------------------------------------------ generation

func _bounds_for(s: Dictionary, py: float) -> Array:
	match s["mode"]:
		GDC.CUBE, GDC.ROBOT:
			return [0.0, HUGE]
		GDC.SHIP, GDC.UFO:
			var lo := maxf(0.0, floorf(py - 0.45) - 2.0)
			return [lo, lo + 10.0]
		GDC.WAVE:
			var lo2 := maxf(0.0, floorf(py - 0.45) - 2.0)
			return [lo2, lo2 + (7.0 if s["mini"] else 9.0)]
		_:
			var lo3 := maxf(0.0, floorf(py - 0.45 + 0.01))
			return [lo3, lo3 + s["H"]]


func _generate_all() -> void:
	var drv := SimDriver.new(PlayerSim.new(), intended)
	terrain_F = 0
	run_x = 0.0
	run_L = 0
	terrain_end_x = HUGE
	mark_ptr = 0
	hold_mark = -1
	level.marks.clear()
	var prev_mode := -1
	for k in secs.size():
		if abort:
			return
		var s: Dictionary = secs[k]
		var cands := _mode_candidates(s, prev_mode, k)
		if isnaps.size() > 4:
			isnaps = isnaps.slice(isnaps.size() - 4)
		var st := _save_state()
		var snap: SimDriver = drv.clone() if k > 0 else null
		var best_i := 0
		var best_ratio := -1.0
		var tried := 0
		for ci in cands.size() + 1:
			var m: int
			if ci < cands.size():
				m = cands[ci]
			else:
				if best_i == tried - 1:
					break     # the last attempt already was the best one
				m = cands[best_i]
			if tried > 0:
				_restore_state(st)
				if snap != null:
					drv.sim = snap.sim.clone()
					drv.k = snap.k
			tried += 1
			_setup_mode(s, m, k)
			if k == 0:
				var b0 := _bounds_for(s, 0.45)
				level.start = {"mode": m, "speed": s["speed"], "gs": 1.0, "mini": false,
					"lo": b0[0], "hi": b0[1], "mirror": false}
				s["lo"] = b0[0]
				s["hi"] = b0[1]
				var sim0 := PlayerSim.new()
				sim0.reset_from(level)
				drv.sim = sim0
				drv.k = 0
				_init_variants(drv)
				prev_terrain = m in TERRAIN_MODES
			s["x0"] = drv.sim.x
			if k > 0:
				_place_portals(s, drv)
			var res: Dictionary
			var tp0 := Time.get_ticks_usec()
			match m:
				GDC.CUBE, GDC.ROBOT:
					res = _gen_terrain(s, drv)
				GDC.SHIP, GDC.UFO, GDC.WAVE:
					res = _gen_corridor(s, drv)
				_:
					res = _gen_flipper(s, drv)
			var tp1 := Time.get_ticks_usec()
			var ratio := _enforce(s, res)
			_prof("gen", tp1 - tp0)
			_prof("enforce", Time.get_ticks_usec() - tp1)
			s["enforce"] = ratio
			s["vr"] = res["vr"]
			if ci >= cands.size() or ratio >= 0.85:
				break
			if ratio > best_ratio:
				best_ratio = ratio
				best_i = ci
		_commit_variants(s["vr"])
		s.erase("vr")
		s["variants"] = vr_kept_last
		s["x1"] = drv.sim.x
		prev_mode = s["mode"]
		recent_modes.append(prev_mode)
		if recent_modes.size() > 3:
			recent_modes.pop_front()
		level.sections.append({"x0": s["x0"], "x1": s["x1"], "t0": s["t0"], "t1": s["t1"],
			"mode": s["mode"], "scheme": s["scheme"], "kiai": s["kiai"], "speed": s["speed"]})
		level.gen_log.append("sec %d  %5.1fs-%5.1fs  %-6s %s%s%s  nps=%.1f  enforced=%d%%  tries=%d" % [k, s["t0"], s["t1"],
			GDC.MODE_NAMES[s["mode"]], GDC.SPEED_NAMES[s["speed"]],
			" grav" if s["gs"] < 0 else "", " mini" if s["mini"] else "", s["nps"], int(s["enforce"] * 100.0), tried])
		progress = 0.05 + 0.83 * float(k + 1) / secs.size()
	level.end_x = drv.sim.x
	level.version += 1      # sims cache end_x
	if prev_terrain:
		_close_run(drv.sim.x + 40.0)
	level.ensure_walls(int(ceilf((level.end_x + 40.0) / LevelData.WALL_DX)))
	level.gen_log.append("enforcement: missed notes kill %d/%d, extra presses kill %d/%d, early releases kill %d/%d" % [
		enforce_stats["miss_ok"], enforce_stats["miss"], enforce_stats["extra_ok"], enforce_stats["extra"],
		enforce_stats["release_ok"], enforce_stats["release"]])


func _save_state() -> Dictionary:
	return {
		"objs": level.objs.size(), "wf": level.wall_floor.duplicate(), "wc": level.wall_ceil.duplicate(),
		"runs": runs.duplicate(true), "run_x": run_x, "run_L": run_L, "F": terrain_F,
		"prev_terrain": prev_terrain, "tex": terrain_end_x, "pads": pad_cells.duplicate(),
		"marks": level.marks.size(), "mark_ptr": mark_ptr, "hold_mark": hold_mark,
		"stats": enforce_stats.duplicate(), "snaps": isnaps.duplicate(),
	}


func _restore_state(st: Dictionary) -> void:
	for i in range(st["objs"], level.objs.size()):
		level.set_removed(i, true)
	level.wall_floor = st["wf"].duplicate()
	level.wall_ceil = st["wc"].duplicate()
	level.version += 1
	runs = st["runs"].duplicate(true)
	run_x = st["run_x"]
	run_L = st["run_L"]
	terrain_F = st["F"]
	prev_terrain = st["prev_terrain"]
	terrain_end_x = st["tex"]
	pad_cells = st["pads"].duplicate()
	level.marks.resize(st["marks"])
	mark_ptr = st["mark_ptr"]
	hold_mark = st["hold_mark"]
	enforce_stats = st["stats"].duplicate()
	isnaps = st["snaps"].duplicate()


func variant_specs() -> Array:
	return [[-tol, tap_len], [tol, tap_len], [-tol * 0.66, tap_len], [tol * 0.66, tap_len], [-tol * 0.33, tap_len], [tol * 0.33, tap_len], [0.0, 0.04], [0.0, 0.12]]


## Variant players (early / late / short / long taps) run through the whole
## level alongside the intended path, so each section sees the real spread.
func _init_variants(start: SimDriver) -> void:
	vdrvs.clear()
	for spec in variant_specs():
		vdrvs.append(SimDriver.new(start.sim.clone(), build_inputs(spec[0], spec[1])))


func _place_portals(s: Dictionary, drv: SimDriver) -> void:
	var sim := drv.sim
	var items: Array = []
	var mode_change: bool = s["mode"] != sim.mode
	if mode_change:
		items.append(GDC.PORTAL_MODE)
	if s["gs"] != sim.gs:
		items.append(GDC.PORTAL_GRAVITY)
	if s["mini"] != sim.is_mini:
		items.append(GDC.PORTAL_SIZE)
	if s["speed"] != sim.speed_idx:
		items.append(GDC.PORTAL_SPEED)
	if s["mirror"] != sim.mirror:
		items.append(GDC.PORTAL_MIRROR)
	s["lo"] = sim.lo
	s["hi"] = sim.hi
	if items.is_empty():
		return
	var first_t: float = notes[s["i0"]]["t"]
	var avail_t := maxf(first_t - sim.time() - 0.03, 0.02)
	var avail := avail_t * sim.speed
	var gap := clampf(avail / items.size(), 0.05, 1.0)
	var off := minf(0.3, gap * 0.5)
	var probe := drv.clone()
	for i in items.size():
		var px := sim.x + off + gap * i
		var guard := 0
		while probe.sim.x < px and guard < 2000:
			probe.step()
			guard += 1
		var py := probe.sim.y
		var kind: int = items[i]
		var data := {}
		match kind:
			GDC.PORTAL_MODE:
				var b := _bounds_for(s, py)
				data = {"mode": s["mode"], "lo": b[0], "hi": b[1]}
				s["lo"] = b[0]
				s["hi"] = b[1]
				if prev_terrain and not (s["mode"] in TERRAIN_MODES):
					_close_run(px + 0.5)
					terrain_end_x = px + 0.5
					prev_terrain = false
			GDC.PORTAL_GRAVITY:
				data = {"gs": s["gs"]}
			GDC.PORTAL_SIZE:
				data = {"mini": s["mini"]}
			GDC.PORTAL_SPEED:
				data = {"speed": s["speed"]}
			GDC.PORTAL_MIRROR:
				data = {"mirror": s["mirror"]}
		var p := LevelData.make_portal(px, py, kind, data)
		level.add(p)


func _tick(drv: SimDriver) -> void:
	var sim := drv.sim
	if sim.terrain_floor > -HUGE * 0.5 and not (sim.mode in TERRAIN_MODES) and sim.x - sim.half() >= terrain_end_x:
		sim.terrain_floor = -HUGE
	if sim.tick % 12 == 0:
		isnaps.append(drv.clone())
	drv.step()
	# osu!-style note markers at the exact spot the player is when a note hits
	while mark_ptr < notes.size() and notes[mark_ptr]["t"] <= sim.time() + 0.000001:
		var nn: Dictionary = notes[mark_ptr]
		level.marks.append({"i": mark_ptr, "x": sim.x, "y": sim.y, "t": nn["t"], "e": nn["e"],
			"hold": nn["hold"], "path": [Vector2(sim.x, sim.y)]})
		hold_mark = level.marks.size() - 1 if nn["hold"] else -1
		mark_ptr += 1
	if hold_mark >= 0:
		var mk: Dictionary = level.marks[hold_mark]
		if sim.time() <= mk["e"]:
			if sim.tick % 3 == 0:
				mk["path"].append(Vector2(sim.x, sim.y))
		else:
			mk["path"].append(Vector2(sim.x, sim.y))
			hold_mark = -1


func _close_run(xe: float) -> void:
	if xe <= run_x + 0.01:
		return
	if run_L > 0:
		level.add(LevelData.make_block(run_x, 0.0, xe - run_x, float(run_L)))
	runs.append([run_x, xe, run_L])
	run_x = xe


func _level_at(xa: float, xb: float) -> int:
	if xa >= run_x - 0.001:
		return run_L
	for i in range(runs.size() - 1, -1, -1):
		var r: Array = runs[i]
		if xa >= r[0] - 0.001 and xb <= r[1] + 0.001:
			return r[2]
		if r[1] < xa:
			break
	return -1


## Runs every variant through the section. Returns the advanced drivers (to
## commit on success), how many survived and the first terrain block that
## killed a variant.
func _prof(k: String, us: int) -> void:
	prof[k] = prof.get(k, 0) + us


## Calls fn(i) for i in [0, n). Independent simulations (they only read the
## level) go to the worker pool; results must be written to per-index slots.
func _parallel(n: int, fn: Callable) -> void:
	if not threads or n <= 1:
		for i in n:
			fn.call(i)
		return
	var gid := WorkerThreadPool.add_group_task(fn, n, -1, true, "level gen")
	WorkerThreadPool.wait_for_group_task_completion(gid)


## Splits [0, n) into one contiguous chunk per worker thread and calls
## fn(from, to) for each, so per-chunk scratch objects can be reused.
func _parallel_chunks(n: int, fn: Callable) -> void:
	var chunks := mini(n, maxi(1, OS.get_processor_count()) * 2) if threads else 1
	if chunks <= 0:
		return
	_parallel(chunks, func(c: int) -> void:
		fn.call(n * c / chunks, n * (c + 1) / chunks))


func _variant_runs(s: Dictionary, env: Envelope, intended_end: SimDriver) -> Dictionary:
	var tpv := Time.get_ticks_usec()
	var res := {"new": [], "kept": 0, "dead_block": -1}
	var n := vdrvs.size()
	var out: Array = []
	out.resize(n)
	var t1: float = s["t1"]
	_parallel(n, func(i: int) -> void:
		var d: SimDriver = vdrvs[i].clone()
		d.sim.terrain_floor = -HUGE
		var buf := PackedFloat32Array()
		d.k = d.sim.run_record(d.ins, d.k, t1 - 0.000001, 400000, buf)
		out[i] = [d, not d.sim.dead, buf])
	# merge in order (deterministic, same as a sequential run)
	for i in n:
		var d: SimDriver = out[i][0]
		var buf: PackedFloat32Array = out[i][2]
		if out[i][1]:
			res["kept"] += 1
			var j := 0
			while j < buf.size():
				env.add(buf[j], buf[j + 1], buf[j + 2])
				j += 3
			res["new"].append(d)
		else:
			if d.sim.death_obj >= 0 and res["dead_block"] < 0 and level.objs[d.sim.death_obj].type == GDC.OBJ_BLOCK:
				res["dead_block"] = d.sim.death_obj
			var r := intended_end.clone()
			r.seek_inputs(d.ins)
			res["new"].append(r)
	_prof("variants", Time.get_ticks_usec() - tpv)
	return res


func _commit_variants(res: Dictionary) -> void:
	vdrvs = res["new"]
	vr_kept_last = res["kept"]


func _gen_terrain(s: Dictionary, drv: SimDriver) -> Dictionary:
	if not prev_terrain:
		terrain_F = 0
		run_x = drv.sim.x
		run_L = 0
		terrain_end_x = HUGE
	prev_terrain = true
	var snap := drv.clone()
	var st := _save_state()
	var forbid := {}
	for attempt in 6:
		if attempt > 0:
			_restore_state(st)
			drv.sim = snap.sim.clone()
			drv.k = snap.k
		var x_start := drv.sim.x
		var est_len: float = (s["t1"] - s["t0"]) * GDC.SPEEDS[4] + 6.0
		var env := Envelope.new(x_start - 1.0, x_start + est_len)
		_terrain_pass(s, drv, env, forbid, attempt >= 5)
		var x_end := drv.sim.x
		# variants run against real blocks; the open run gets a temporary block
		var tmp := _temp_run_block(x_end)
		var vr := _variant_runs(s, env, drv)
		if tmp >= 0:
			level.set_removed(tmp, true)
		var db: int = vr["dead_block"]
		if db >= st["objs"] and attempt < 5:
			forbid[roundf(level.objs[db].x)] = true
			continue
		_terrain_spikes(env, x_start, x_end)
		return {"env": env, "vr": vr, "x0": x_start, "x1": x_end}
	return {}


func _temp_run_block(x_end: float) -> int:
	if run_L > 0:
		return level.add(LevelData.make_block(run_x, 0.0, x_end + 3.0 - run_x, float(run_L)))
	return -1


func _terrain_pass(s: Dictionary, drv: SimDriver, env: Envelope, forbid: Dictionary, no_changes: bool) -> void:
	var sim := drv.sim
	var prev_rv := sim.vy * sim.gs
	var last_land_t := sim.time()
	var pad_done := false
	var was_ground := sim.on_ground
	while sim.time() < s["t1"] - 0.000001:
		sim.terrain_floor = float(terrain_F)
		var tn := sim.time() + GDC.TICK
		var terrain_mode := sim.mode in TERRAIN_MODES
		if terrain_mode and drv.press_this_tick() and not sim.on_ground:
			if not _lands_soon(sim):
				_place_orb(sim)
		elif terrain_mode and sim.on_ground and not pad_done and tn - last_land_t > 0.2:
			var np := drv.next_press_time()
			if false and np - tn > 1.05:
				_place_pad(sim)
			pad_done = true
		_tick(drv)
		env.add(sim.x, sim.y, sim.half())
		if sim.on_ground and not was_ground:
			last_land_t = sim.time()
			pad_done = false
		was_ground = sim.on_ground
		var rv := sim.vy * sim.gs
		if terrain_mode and not sim.on_ground and prev_rv > 0.0 and rv <= 0.0:
			var nf := _choose_level(sim)
			var xc := roundf(sim.x)
			if nf != terrain_F and xc > run_x + 1.0 and not no_changes and not forbid.has(xc):
				_close_run(xc)
				run_L = nf
				terrain_F = nf
				sim.terrain_floor = float(nf)
		prev_rv = rv


func _terrain_spikes(env: Envelope, x_start: float, x_end: float) -> void:
	# spikes wherever every acceptable path is in the air
	var c_from := int(ceilf(x_start + 1.0))
	var c_to := int(floorf(x_end - 2.0))
	for c in range(c_from, c_to + 1):
		var L := _level_at(c, c + 1.0)
		if L < 0 or pad_cells.has(c):
			continue
		var clear := env.min_bot(c + 0.3, c + 0.7) - L
		if clear > 1.0e8:
			continue
		if clear >= 0.78:
			level.add(LevelData.make_spike(c, L, false, false))
		elif clear >= 0.45:
			level.add(LevelData.make_spike(c, L, true, false))


func _floor_now(sim: PlayerSim) -> float:
	return maxf(sim.lo, sim.terrain_floor)


func _lands_soon(sim: PlayerSim) -> bool:
	var rv := sim.vy * sim.gs
	if rv >= 0.0 or sim.gs < 0.0:
		return false
	var dist := sim.y - sim.half() - _floor_now(sim)
	var v := -rv
	var g := PlayerSim.CUBE_G
	var t := (-v + sqrt(v * v + 2.0 * g * maxf(dist, 0.0))) / g
	return t < 0.04


func _place_orb(sim: PlayerSim) -> void:
	var rel := sim.y - sim.half() - _floor_now(sim)
	var kind := GDC.ORB_YELLOW
	if rel > 4.2:
		kind = GDC.ORB_BLACK if rng.randf() < 0.5 else GDC.ORB_PINK
	elif rel > 2.6:
		kind = GDC.ORB_PINK
	elif rel < 1.2 and rng.randf() < 0.15:
		kind = GDC.ORB_RED
	var ox := sim.x + sim.speed * GDC.TICK
	level.add(LevelData.make_orb(ox, sim.y, kind))


func _place_pad(sim: PlayerSim) -> void:
	var c := int(floorf(sim.x + sim.half() + 0.9))
	var L := terrain_F
	if absf(_floor_now(sim) - L) > 0.01:
		return
	if c < run_x + 0.001:
		return
	pad_cells[c] = true
	level.add(LevelData.make_pad(c, L, GDC.PAD_YELLOW, false))


func _choose_level(sim: PlayerSim) -> int:
	if rng.randf() > 0.42:
		return terrain_F
	var bottom := sim.y - sim.half()
	var opts: Array = []
	for L in range(maxi(0, terrain_F - 2), mini(MAX_LEVEL, terrain_F + 1) + 1):
		if L == terrain_F:
			continue
		if bottom < L + 0.65:
			continue
		opts.append(L)
	if opts.is_empty():
		return terrain_F
	return opts[rng.randi_range(0, opts.size() - 1)]


func _gen_corridor(s: Dictionary, drv: SimDriver) -> Dictionary:
	var sim := drv.sim
	var x_start := sim.x
	var est_len: float = (s["t1"] - s["t0"]) * GDC.SPEEDS[4] + 6.0
	var env := Envelope.new(x_start - 1.0, x_start + est_len)
	while sim.time() < s["t1"] - 0.000001:
		# ship taps get a yellow orb: a visible kick that must be clicked
		if sim.mode == GDC.SHIP and drv.press_this_tick() and mark_ptr < notes.size() and not notes[mark_ptr]["hold"]:
			level.add(LevelData.make_orb(sim.x + sim.speed * GDC.TICK, sim.y, GDC.ORB_YELLOW))
		_tick(drv)
		env.add(sim.x, sim.y, sim.half())
	var x_end := sim.x
	var vr := _variant_runs(s, env, drv)
	_build_walls(s, env, x_start, x_end)
	return {"env": env, "vr": vr, "x0": x_start, "x1": x_end}


func _build_walls(s: Dictionary, env: Envelope, x_start: float, x_end: float) -> void:
	var DX := LevelData.WALL_DX
	var lo: float = s["lo"]
	var hi: float = s["hi"]
	var m := 0.85
	if s["mode"] == GDC.WAVE:
		m = 0.6 if s["mini"] else 0.7
	var slope := 2.0 if (s["mode"] == GDC.WAVE and s["mini"]) else 1.0
	var i0 := int(ceilf((x_start + 2.0) / DX))
	var i1 := int(floorf((x_end - 1.5) / DX))
	if i1 <= i0 + 2:
		return
	level.ensure_walls(i1 + 4)
	var n := i1 - i0 + 1
	var fl := PackedFloat32Array()
	var ce := PackedFloat32Array()
	fl.resize(n)
	ce.resize(n)
	for j in n:
		var x := (i0 + j) * DX
		var b := env.min_bot(x - 0.6, x + 0.6)
		var t := env.max_top(x - 0.6, x + 0.6)
		if b > 1.0e8:
			fl[j] = lo
			ce[j] = hi
			continue
		fl[j] = maxf(floorf((b - m) * 2.0) / 2.0, lo)
		ce[j] = minf(ceilf((t + m) * 2.0) / 2.0, hi)
	# ends ramp back to the bounds
	fl[0] = lo
	fl[n - 1] = lo
	ce[0] = hi
	ce[n - 1] = hi
	var step := slope * DX
	for _pass in 2:
		for j in range(1, n):
			fl[j] = minf(fl[j], fl[j - 1] + step)
			ce[j] = maxf(ce[j], ce[j - 1] - step)
		for j in range(n - 2, -1, -1):
			fl[j] = minf(fl[j], fl[j + 1] + step)
			ce[j] = maxf(ce[j], ce[j + 1] - step)
	for j in n:
		var i := i0 + j
		level.wall_floor[i] = fl[j] if fl[j] > lo + 0.3 else LevelData.NONE_FLOOR
		level.wall_ceil[i] = ce[j] if ce[j] < hi - 0.3 else LevelData.NONE_CEIL
	# spikes on the bounds where no wall covers them (UFO / ship resting zones)
	if s["mode"] != GDC.WAVE:
		for c in range(int(ceilf(x_start + 2.0)), int(floorf(x_end - 2.0)) + 1):
			var ia := int(floorf(c / DX))
			var ib := ia + 2
			if ib >= level.wall_floor.size():
				break
			var free_floor := level.wall_floor[ia] <= LevelData.NONE_FLOOR * 0.5 and level.wall_floor[ib] <= LevelData.NONE_FLOOR * 0.5
			var free_ceil := level.wall_ceil[ia] >= LevelData.NONE_CEIL * 0.5 and level.wall_ceil[ib] >= LevelData.NONE_CEIL * 0.5
			var mb := env.min_bot(c + 0.3, c + 0.7)
			if mb > 1.0e8:
				continue
			if free_floor and mb - lo >= 0.9:
				level.add(LevelData.make_spike(c, lo, false, false))
			if free_ceil and hi - env.max_top(c + 0.3, c + 0.7) >= 0.9:
				level.add(LevelData.make_spike(c, hi - 1.0, false, true))
	# keep the wall polyline continuous: a sample next to a wall gets the bound value
	for j in n:
		var i := i0 + j
		if level.wall_floor[i] <= LevelData.NONE_FLOOR * 0.5:
			var left := i > 0 and level.wall_floor[i - 1] > LevelData.NONE_FLOOR * 0.5
			var right := i + 1 < level.wall_floor.size() and level.wall_floor[i + 1] > LevelData.NONE_FLOOR * 0.5
			if left or right:
				level.wall_floor[i] = lo
		if level.wall_ceil[i] >= LevelData.NONE_CEIL * 0.5:
			var left2 := i > 0 and level.wall_ceil[i - 1] < LevelData.NONE_CEIL * 0.5
			var right2 := i + 1 < level.wall_ceil.size() and level.wall_ceil[i + 1] < LevelData.NONE_CEIL * 0.5
			if left2 or right2:
				level.wall_ceil[i] = hi
	level.version += 1      # sims cache the wall arrays


func _gen_flipper(s: Dictionary, drv: SimDriver) -> Dictionary:
	var sim := drv.sim
	var x_start := sim.x
	var est_len: float = (s["t1"] - s["t0"]) * GDC.SPEEDS[4] + 6.0
	var env := Envelope.new(x_start - 1.0, x_start + est_len)
	while sim.time() < s["t1"] - 0.000001:
		_tick(drv)
		env.add(sim.x, sim.y, sim.half())
	var x_end := sim.x
	var vr := _variant_runs(s, env, drv)
	var lo: float = s["lo"]
	var hi: float = s["hi"]
	for c in range(int(ceilf(x_start + 1.5)), int(floorf(x_end - 2.0)) + 1):
		var mb := env.min_bot(c + 0.3, c + 0.7)
		if mb > 1.0e8:
			continue
		var cb := mb - lo
		if cb >= 0.78:
			level.add(LevelData.make_spike(c, lo, false, false))
		elif cb >= 0.45:
			level.add(LevelData.make_spike(c, lo, true, false))
		var ct := hi - env.max_top(c + 0.3, c + 0.7)
		if ct >= 0.78:
			level.add(LevelData.make_spike(c, hi - 1.0, false, true))
		elif ct >= 0.45:
			level.add(LevelData.make_spike(c, hi - 1.0, true, true))
	return {"env": env, "vr": vr, "x0": x_start, "x1": x_end}


# ------------------------------------------------------------------ enforcement

## Makes every note of the section matter. Returns the share of notes whose
## miss is lethal.
func _enforce(s: Dictionary, res: Dictionary) -> float:
	if res.is_empty() or isnaps.is_empty():
		return 0.0
	var env: Envelope = res["env"]
	var x_end: float = res["x1"]
	var tmp := -1
	if s["mode"] in TERRAIN_MODES:
		tmp = _temp_run_block(x_end)
	var i0: int = s["i0"]
	var i1: int = s["i1"]
	# every deviation to punish, in order: [kind, t_dev, t_limit, inputs]
	var jobs: Array = []
	for i in range(i0, i1 + 1):
		var nt: float = notes[i]["t"]
		if nt > s["t1"] - 0.05:
			continue
		var limit := minf(nt + 0.9, s["t1"] + 0.2)
		jobs.append(["miss", nt, limit, _window_inputs(nt - 0.2, limit, i, -1.0, -1)])
		# slider must be held to the end
		if notes[i]["hold"] and notes[i]["e"] - nt >= 0.3:
			var rel: float = nt + (notes[i]["e"] - nt) * 0.45
			var lim2 := minf(rel + 0.8, s["t1"] + 0.2)
			jobs.append(["release", rel, lim2, _window_inputs(nt - 0.2, lim2, -1, -1.0, i, rel)])
		# no spamming in pauses
		if i < i1:
			var free_from: float = notes[i]["e"] if notes[i]["hold"] else nt + tap_len
			var nxt: float = notes[i + 1]["t"]
			if nxt - free_from >= 0.45:
				var tx := free_from + (nxt - free_from) * 0.5
				var lim3 := minf(tx + 0.8, nxt + 0.25)
				jobs.append(["extra", tx, lim3, _window_inputs(tx - 0.2, lim3, -1, tx, -1)])
	# Pre-check all deviations in parallel against the current level. Hazards
	# placed later only add death, so a deviant that already dies here would
	# also die in the sequential pass; only survivors need the sequential path.
	var tpre := Time.get_ticks_usec()
	var dies: Array = []
	dies.resize(jobs.size())
	var paths: Array = []
	paths.resize(jobs.size())
	var bases: Array = []
	for jb in jobs:
		bases.append(_snap_before(jb[1] - 0.03).sim)
	_parallel_chunks(jobs.size(), func(from: int, to: int) -> void:
		var sim := PlayerSim.new()      # one scratch sim per chunk
		for j in range(from, to):
			var jb: Array = jobs[j]
			sim.copy_from(bases[j])
			var k := sim.seek(jb[3])
			sim.terrain_floor = -HUGE
			var pth: Array = []
			dies[j] = sim.run_deviant(jb[3], k, jb[2], jb[1], pth)
			paths[j] = pth)
	_prof("enf_pre", Time.get_ticks_usec() - tpre)
	var total := 0
	var ok := 0
	var added: Array = []      # x ranges of hazards kept since the pre-check
	for j in jobs.size():
		var jb: Array = jobs[j]
		var kind: String = jb[0]
		var lethal: bool = dies[j]
		if not lethal:
			# the pre-check run is still exact if no new hazard is near its path
			var pth: Array = paths[j]
			var xa: float = _snap_before(jb[1] - 0.03).sim.x - 2.0
			var xb: float = (pth[pth.size() - 1][0] if not pth.is_empty() else xa) + 2.0
			var fresh := true
			for r in added:
				if r[1] >= xa and r[0] <= xb:
					fresh = false
					break
			var n_before := level.objs.size()
			lethal = _make_lethal(jb[1], jb[2], jb[3], env, x_end, pth if fresh else [])
			for oi in range(n_before, level.objs.size()):
				var o: LevelData.Obj = level.objs[oi]
				if not o.removed:
					added.append([minf(o.x, o.hx0), maxf(o.x + o.w, o.hx1)])
		enforce_stats[kind] += 1
		if lethal:
			enforce_stats[kind + "_ok"] += 1
		if kind == "miss":
			total += 1
			if lethal:
				ok += 1
	if tmp >= 0:
		level.set_removed(tmp, true)
	return float(ok) / maxf(total, 1.0)


## Input events in [t_from, t_to]: optionally skipping a note, adding an extra
## tap, or releasing a hold early.
func _window_inputs(t_from: float, t_to: float, skip_i: int, extra_t: float, early_i: int, early_t: float = 0.0) -> Array:
	var res: Array = []
	var n := notes.size()
	var j := _first_note_after(t_from - 3.0)
	while j < n and notes[j]["t"] <= t_to + 0.5:
		var nn: Dictionary = notes[j]
		if j != skip_i:
			var tp: float = nn["t"]
			var tr: float = nn["e"] if nn["hold"] else tp + tap_len
			if j + 1 < n:
				tr = minf(tr, notes[j + 1]["t"] - 0.008)
			if j == early_i:
				tr = early_t
			tr = maxf(tr, tp + 0.004)
			res.append([tp, true])
			res.append([tr, false])
		j += 1
	if extra_t >= 0.0:
		res.append([extra_t, true])
		res.append([extra_t + tap_len, false])
		res.sort_custom(func(a, b): return a[0] < b[0])
	return res


func _first_note_after(t: float) -> int:
	var lo := 0
	var hi := notes.size()
	while lo < hi:
		var mid := (lo + hi) >> 1
		if notes[mid]["t"] < t:
			lo = mid + 1
		else:
			hi = mid
	return lo


func _snap_before(t: float) -> SimDriver:
	var best: SimDriver = isnaps[0]
	var lo := 0
	var hi := isnaps.size() - 1
	while lo <= hi:
		var mid := (lo + hi) >> 1
		var sd: SimDriver = isnaps[mid]
		if sd.sim.time() <= t:
			best = sd
			lo = mid + 1
		else:
			hi = mid - 1
	return best


## Simulates a deviating player from the intended state before t_dev. If it
## survives, places a hazard where it leaves the acceptable envelope.
## Returns true when the deviation is lethal.
## known_path: the path of a run that is known to survive on the current level
## (skips re-simulating it).
func _make_lethal(t_dev: float, t_limit: float, ins: Array, env: Envelope, x_end: float, known_path: Array = []) -> bool:
	var base := _snap_before(t_dev - 0.03)
	var path: Array = known_path
	if path.is_empty():
		if _deviant_dies(base, ins, t_limit, t_dev, path):
			return true
	var start := 0
	for _try in 3:
		var placed := _place_hazard(path, env, x_end, start)
		if placed[0] < 0:
			return false
		var probe: Array = []
		if _deviant_dies(base, ins, t_limit, t_dev, probe):
			return true
		level.set_removed(placed[0], true)
		start = placed[1] + 6
	return false


func _deviant_dies(base: SimDriver, ins: Array, t_limit: float, t_dev: float, path: Array) -> bool:
	var d := base.clone()
	d.seek_inputs(ins)
	d.sim.terrain_floor = -HUGE
	return d.sim.run_deviant(d.ins, d.k, t_limit, t_dev, path)


## Returns [object index or -1, path index used].
func _place_hazard(path: Array, env: Envelope, x_end: float, start: int) -> Array:
	for k in range(start, path.size()):
		var rec: Array = path[k]
		var x: float = rec[0]
		var y: float = rec[1]
		var h: float = rec[2]
		var grounded: bool = rec[3]
		var gsv: float = rec[4]
		if x > x_end - 0.6:
			break
		var eb := env.min_bot(x - h - 0.05, x + h + 0.05)
		var et := env.max_top(x - h - 0.05, x + h + 0.05)
		if eb > 1.0e8:
			continue
		var below := y + h < eb - 0.04
		var above := y - h > et + 0.04
		if not below and not above:
			continue
		var c := roundf(x - 0.5)
		if grounded and gsv > 0.0 and below:
			var ys := y - h
			var room := env.min_bot(c + 0.3, c + 0.7) - ys
			if room >= 0.68:
				return [level.add(LevelData.make_spike(c, ys, false, false)), k]
			if room >= 0.38:
				return [level.add(LevelData.make_spike(c, ys, true, false)), k]
		elif grounded and gsv < 0.0 and above:
			var yc := y + h
			var room2 := yc - env.max_top(c + 0.3, c + 0.7)
			if room2 >= 0.68:
				return [level.add(LevelData.make_spike(c, yc - 1.0, false, true)), k]
			if room2 >= 0.38:
				return [level.add(LevelData.make_spike(c, yc - 1.0, true, true)), k]
		for hr in [0.55, 0.42, 0.3, 0.22]:
			var eb2 := env.min_bot(x - hr - 0.08, x + hr + 0.08)
			var et2 := env.max_top(x - hr - 0.08, x + hr + 0.08)
			if (below and y + hr <= eb2 - 0.06) or (above and y - hr >= et2 + 0.06):
				return [level.add(LevelData.make_saw(x, y, hr / 0.72)), k]
	return [-1, path.size()]


# ------------------------------------------------------------------ verification

func _verify() -> void:
	var tpv := Time.get_ticks_usec()
	# fast path: all players (intended + variants) checked in parallel; when
	# every run finishes nothing needs repairing (same result as sequential)
	var all_ins: Array = [intended]
	for spec in variant_specs():
		all_ins.append(build_inputs(spec[0], spec[1]))
	var passed: Array = []
	passed.resize(all_ins.size())
	_parallel(all_ins.size(), func(i: int) -> void:
		passed[i] = run_check(all_ins[i]))
	if not passed.has(false):
		level.gen_log.append("verify intended: 0 repairs")
		var zeros := PackedStringArray()
		for _i in all_ins.size() - 1:
			zeros.append("0")
		level.gen_log.append("verify variants: %s repairs" % ", ".join(zeros))
		level.gen_log.append("final autoplay: OK")
		level.stats["autoplay_ok"] = true
		_verify_done(tpv)
		return
	var r := _verify_run(intended, true)
	level.gen_log.append("verify intended: %d repairs" % r)
	var reps := PackedStringArray()
	for spec in variant_specs():
		reps.append(str(_verify_run(build_inputs(spec[0], spec[1]), false)))
	level.gen_log.append("verify variants: %s repairs" % ", ".join(reps))
	var ok := run_check(intended)
	level.gen_log.append("final autoplay: %s" % ("OK" if ok else "FAILED"))
	level.stats["autoplay_ok"] = ok
	_verify_done(tpv)


func _verify_done(tpv: int) -> void:
	_prof("verify", Time.get_ticks_usec() - tpv)
	var parts := PackedStringArray()
	for k in prof:
		parts.append("%s %d ms" % [k, prof[k] / 1000])
	level.gen_log.append("profile: " + ", ".join(parts))


func run_check(ins: Array) -> bool:
	var sim := PlayerSim.new()
	sim.reset_from(level)
	return sim.run_to_end(ins, 0, 5000000)


func _verify_run(ins: Array, allow_blocks: bool) -> int:
	var sim := PlayerSim.new()
	sim.reset_from(level)
	var drv := SimDriver.new(sim, ins)
	var snaps: Array = [drv.clone()]
	var next_snap := 25.0
	var repairs := 0
	var guard := 0
	while guard < 5000000:
		guard += 1
		drv.step()
		sim = drv.sim
		if sim.finished:
			break
		if sim.x >= next_snap:
			snaps.append(drv.clone())
			next_snap = sim.x + 25.0
		if sim.dead:
			if repairs > 600 or not _repair(sim, allow_blocks):
				level.gen_log.append("unrepairable death at x=%.1f t=%.2f" % [sim.x, sim.time()])
				return repairs
			repairs += 1
			var dx := sim.x
			var back: SimDriver = snaps[0]
			while snaps.size() > 1:
				var last: SimDriver = snaps[snaps.size() - 1]
				if last.sim.x <= dx - 3.0:
					back = last
					break
				snaps.pop_back()
			drv = back.clone()
			next_snap = drv.sim.x + 25.0
	return repairs


func _repair(sim: PlayerSim, allow_blocks: bool) -> bool:
	if sim.death_obj >= 0:
		var o: LevelData.Obj = level.objs[sim.death_obj]
		if o.type == GDC.OBJ_BLOCK and not allow_blocks:
			return false
		level.set_removed(sim.death_obj, true)
		return true
	if sim.death_wall >= 0:
		var i := sim.death_wall
		for j in range(maxi(i - 3, 0), mini(i + 4, level.wall_floor.size())):
			if sim.death_wall_ceil:
				if level.wall_ceil[j] < LevelData.NONE_CEIL * 0.5:
					level.wall_ceil[j] += 0.5
			else:
				if level.wall_floor[j] > LevelData.NONE_FLOOR * 0.5:
					level.wall_floor[j] -= 0.5
		level.version += 1
		return true
	return false
