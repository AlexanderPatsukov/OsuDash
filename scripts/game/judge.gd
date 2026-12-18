class_name Judge
extends RefCounted
## osu!-style hit judgement layered on top of the GD gameplay.

var notes: Array
var w300 := 0.05
var w100 := 0.1
var w50 := 0.15
var idx := 0
var results := PackedInt32Array()
var c300 := 0
var c100 := 0
var c50 := 0
var cmiss := 0
var combo := 0
var max_combo := 0
var holding := -1
var hp := 1.0
var miss_drain := 0.22
var errors: Array = []        # [error_s, age]
var popups: Array = []        # [text_kind, time]
var hits: Array = []          # [note_index, judgement] for hit effects


func _init(n: Array, od: float, hp_rate: float = 5.0) -> void:
	notes = n
	miss_drain = 0.12 + 0.02 * clampf(hp_rate, 0.0, 10.0)
	w300 = (80.0 - 6.0 * od) / 1000.0
	w100 = (140.0 - 8.0 * od) / 1000.0
	w50 = (200.0 - 10.0 * od) / 1000.0
	results.resize(notes.size())
	results.fill(-1)


func snapshot() -> Dictionary:
	return {"idx": idx, "results": results.duplicate(), "c300": c300, "c100": c100, "c50": c50,
		"cmiss": cmiss, "combo": combo, "max_combo": max_combo, "hp": hp}


func restore(s: Dictionary) -> void:
	idx = s["idx"]
	results = s["results"].duplicate()
	c300 = s["c300"]; c100 = s["c100"]; c50 = s["c50"]; cmiss = s["cmiss"]
	combo = s["combo"]; max_combo = s["max_combo"]
	hp = s.get("hp", 1.0)
	holding = -1
	errors.clear()
	popups.clear()
	hits.clear()


func reset_to(t: float) -> void:
	results.fill(-1)
	idx = 0
	c300 = 0; c100 = 0; c50 = 0; cmiss = 0; combo = 0; max_combo = 0
	hp = 1.0
	holding = -1
	errors.clear()
	popups.clear()
	hits.clear()
	while idx < notes.size() and notes[idx]["t"] < t:
		idx += 1


func on_press(t: float) -> void:
	while idx < notes.size() and results[idx] != -1:
		idx += 1
	if idx >= notes.size():
		return
	var nn: Dictionary = notes[idx]
	var d: float = t - nn["t"]
	if d < -w50:
		return
	var j := 50
	if absf(d) <= w300:
		j = 300
	elif absf(d) <= w100:
		j = 100
	_apply(idx, j)
	errors.append([d, 0.0])
	if errors.size() > 40:
		errors.pop_front()
	if nn["hold"]:
		holding = idx
	idx += 1


func on_release(t: float) -> void:
	if holding < 0:
		return
	var nn: Dictionary = notes[holding]
	var dur: float = nn["e"] - nn["t"]
	if t < nn["e"] - maxf(0.09, dur * 0.2):
		var r := results[holding]
		if r == 300:
			c300 -= 1
			c100 += 1
			results[holding] = 100
		combo = 0
		hp = maxf(0.0, hp - miss_drain * 0.4)
		popups.append(["break", 0.0])
	holding = -1


func update(t: float) -> void:
	while idx < notes.size():
		if results[idx] != -1:
			idx += 1
			continue
		if t > notes[idx]["t"] + w50:
			_apply(idx, 0)
			idx += 1
		else:
			break
	if holding >= 0 and t >= notes[holding]["e"]:
		holding = -1


func _apply(i: int, j: int) -> void:
	results[i] = j
	match j:
		300:
			c300 += 1
			hp = minf(1.0, hp + 0.05)
		100:
			c100 += 1
			hp = minf(1.0, hp + 0.025)
		50:
			c50 += 1
		0:
			cmiss += 1
			hp = maxf(0.0, hp - miss_drain)
	if j == 0:
		combo = 0
	else:
		combo += 1
		max_combo = maxi(max_combo, combo)
	popups.append([str(j), 0.0])
	hits.append([i, j])


func judged() -> int:
	return c300 + c100 + c50 + cmiss


func accuracy() -> float:
	var n := judged()
	if n == 0:
		return 1.0
	return float(300 * c300 + 100 * c100 + 50 * c50) / float(300 * n)


func grade() -> String:
	var n := judged()
	if n == 0:
		return "D"
	var r300 := float(c300) / n
	var r50 := float(c50) / n
	if c300 == n:
		return "SS"
	if r300 > 0.9 and r50 <= 0.01 and cmiss == 0:
		return "S"
	if (r300 > 0.8 and cmiss == 0) or r300 > 0.9:
		return "A"
	if (r300 > 0.7 and cmiss == 0) or r300 > 0.8:
		return "B"
	if r300 > 0.6:
		return "C"
	return "D"
