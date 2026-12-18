class_name OsuBeatmap
extends RefCounted
## Parsed .osu file (any mode; std / taiko / catch / mania hit objects are
## all reduced to press (+ optional hold) events).

enum { CIRCLE, SLIDER, SPINNER, HOLD }

var path := ""
var folder := ""
var format_version := 14
var audio_file := ""
var audio_lead_in := 0
var preview_time := -1
var mode := 0
var title := ""
var title_unicode := ""
var artist := ""
var artist_unicode := ""
var creator := ""
var version := ""
var source := ""
var tags := ""
var set_id := -1
var map_id := -1
var hp := 5.0
var cs := 5.0
var od := 5.0
var ar := -1.0
var slider_mult := 1.4
var slider_tick := 1.0
var bg_file := ""
var breaks: Array = []        # [[start_ms, end_ms]]
var timing: Array = []        # {t, beat, meter, unin, kiai}
var objects: Array = []       # {t, type, end, nc}
var light_last_ms := -1.0     # set by the fast list parser
var combo_colours: Array = []  # [Color] from [Colours] (may be empty)


func audio_path() -> String:
	return folder.path_join(audio_file)


func bg_path() -> String:
	if bg_file == "":
		return ""
	return folder.path_join(bg_file)


func display_title() -> String:
	return title


func full_name() -> String:
	return "%s - %s [%s]" % [artist, title, version]


func first_time_ms() -> float:
	return objects[0]["t"] if not objects.is_empty() else 0.0


func last_time_ms() -> float:
	if light_last_ms >= 0.0:
		return light_last_ms
	var m := 0.0
	for o in objects:
		m = maxf(m, o["end"])
	return m


func length_s() -> float:
	if objects.is_empty():
		return 0.0
	return (last_time_ms() - first_time_ms()) / 1000.0


func main_bpm() -> float:
	# BPM of the longest-lasting uninherited section
	var best := 0.0
	var best_bpm := 120.0
	var last_t := last_time_ms()
	var unin: Array = []
	for tp in timing:
		if tp["unin"]:
			unin.append(tp)
	for i in unin.size():
		var t0: float = unin[i]["t"]
		var t1: float = unin[i + 1]["t"] if i + 1 < unin.size() else maxf(last_t, t0)
		var d := t1 - t0
		if d >= best and unin[i]["beat"] > 0.0:
			best = d
			best_bpm = 60000.0 / unin[i]["beat"]
	return best_bpm


func kiai_ranges() -> Array:
	var res: Array = []
	var on := false
	var start := 0.0
	for tp in timing:
		if tp["kiai"] and not on:
			on = true
			start = tp["t"]
		elif not tp["kiai"] and on:
			on = false
			res.append([start / 1000.0, tp["t"] / 1000.0])
	if on:
		res.append([start / 1000.0, last_time_ms() / 1000.0 + 5.0])
	return res


## Rough difficulty estimate on the osu! star scale (density + OD based).
func estimate_stars() -> float:
	var times := PackedFloat32Array()
	for o in objects:
		times.append(o["t"])
	return stars_from_times(times, length_s(), od)


## Rough difficulty on the osu! star scale from object times (ms, sorted).
static func stars_from_times(times: PackedFloat32Array, len_s: float, od_v: float) -> float:
	var n := times.size()
	if n < 2:
		return 0.5
	# peak notes-per-second over 4s windows
	var peak := 0.0
	var j := 0
	for i in n:
		while times[i] - times[j] > 4000.0:
			j += 1
		peak = maxf(peak, float(i - j + 1) / 4.0)
	var avg := float(n) / maxf(len_s, 1.0)
	return clampf(0.5 + peak * 0.5 + avg * 0.15 + od_v * 0.05, 0.5, 12.0)


## GD difficulty face index from stars: 0 easy .. 4 insane, 5 demon
static func face_for(stars: float) -> int:
	if stars < 2.0:
		return 0
	if stars < 2.7:
		return 1
	if stars < 4.0:
		return 2
	if stars < 5.3:
		return 3
	if stars < 6.5:
		return 4
	return 5


func beat_times(t_from: float, t_to: float) -> PackedFloat32Array:
	var res := PackedFloat32Array()
	var unin: Array = []
	for tp in timing:
		if tp["unin"] and tp["beat"] > 0.0:
			unin.append(tp)
	if unin.is_empty():
		return res
	for i in unin.size():
		var start: float = unin[i]["t"] / 1000.0
		var bl: float = unin[i]["beat"] / 1000.0
		var stop: float = unin[i + 1]["t"] / 1000.0 if i + 1 < unin.size() else t_to
		if i == 0:
			while start > t_from:
				start -= bl
		var t := start
		while t < stop and t < t_to:
			if t >= t_from:
				res.append(t)
			t += bl
	return res
