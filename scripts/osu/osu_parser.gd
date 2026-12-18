class_name OsuParser
extends RefCounted
## .osu text format parser.


## Reads a .osu file as text, handling UTF-16 files (BOM FF FE / FE FF).
static func read_text(path: String) -> String:
	var b := FileAccess.get_file_as_bytes(path)
	if b.size() >= 2 and b[0] == 0xFF and b[1] == 0xFE:
		return b.slice(2).get_string_from_utf16()
	if b.size() >= 2 and b[0] == 0xFE and b[1] == 0xFF:
		var sw := PackedByteArray()
		sw.resize(b.size() - 2)
		for i in range(2, b.size() - 1, 2):
			sw[i - 2] = b[i + 1]
			sw[i - 1] = b[i]
		return sw.get_string_from_utf16()
	return b.get_string_from_utf8()


static func parse_file(path: String) -> OsuBeatmap:
	var text := read_text(path)
	if text == "":
		return null
	var bm := parse_text(text)
	if bm == null:
		return null
	bm.path = path
	bm.folder = path.get_base_dir()
	return bm


## Fast parse for the song list: headers + object times only (slider math
## just for the last object). Returns a library entry or {} if unusable.
static func parse_light_entry(path: String) -> Dictionary:
	var text := read_text(path)
	var hs := text.find("[HitObjects]")
	if hs < 0:
		return {}
	var bm := OsuBeatmap.new()
	bm.path = path
	bm.folder = path.get_base_dir()
	var section := ""
	for raw in text.substr(0, hs).split("\n", false):
		var line := raw.strip_edges()
		if line == "" or line.begins_with("//"):
			continue
		if line.begins_with("[") and line.ends_with("]"):
			section = line.substr(1, line.length() - 2)
			continue
		match section:
			"General", "Metadata", "Difficulty":
				var c := line.find(":")
				if c > 0:
					_kv(bm, line.substr(0, c).strip_edges(), line.substr(c + 1).strip_edges())
			"Events":
				if line.begins_with("0,") or line.begins_with("2,") or line.begins_with("Break"):
					_event(bm, line)
			"TimingPoints":
				_timing(bm, line)
	var times := PackedFloat32Array()
	var last_line := ""
	var last_t := -1.0e9
	for raw in text.substr(hs + 12).split("\n", false):
		if raw.length() < 7:
			continue
		var t := raw.get_slice(",", 2).to_float()
		times.append(t)
		if t >= last_t:
			last_t = t
			last_line = raw.strip_edges()
	if times.size() < 2:
		return {}
	times.sort()
	bm.timing.sort_custom(func(a, b): return a["t"] < b["t"] or (a["t"] == b["t"] and a["unin"] and not b["unin"]))
	_hit_object(bm, last_line)
	_compute_slider_ends(bm)
	var end_ms: float = maxf(bm.objects[0]["end"], times[times.size() - 1]) if not bm.objects.is_empty() else times[times.size() - 1]
	bm.light_last_ms = end_ms
	var len_s := (end_ms - times[0]) / 1000.0
	return {
		"path": path, "folder": bm.folder, "title": bm.title, "artist": bm.artist,
		"creator": bm.creator, "version": bm.version, "audio": bm.audio_path(), "bg": bm.bg_path(),
		"length": len_s, "bpm": bm.main_bpm(), "objects": times.size(),
		"stars": OsuBeatmap.stars_from_times(times, len_s, bm.od), "preview": bm.preview_time,
		"mode": bm.mode, "od": bm.od,
	}


static func parse_text(text: String) -> OsuBeatmap:
	var bm := OsuBeatmap.new()
	var lines := text.split("\n")
	if lines.is_empty():
		return null
	var first := lines[0].strip_edges()
	if first.begins_with("﻿"):
		first = first.substr(1)
	if first.begins_with("osu file format v"):
		bm.format_version = first.substr(17).to_int()
	var section := ""
	for raw in lines:
		var line := raw.strip_edges()
		if line == "" or line.begins_with("//"):
			continue
		if line.begins_with("[") and line.ends_with("]"):
			section = line.substr(1, line.length() - 2)
			continue
		match section:
			"General", "Metadata", "Difficulty":
				var c := line.find(":")
				if c < 0:
					continue
				var key := line.substr(0, c).strip_edges()
				var val := line.substr(c + 1).strip_edges()
				_kv(bm, key, val)
			"Events":
				_event(bm, line)
			"TimingPoints":
				_timing(bm, line)
			"HitObjects":
				_hit_object(bm, line)
			"Colours":
				if line.begins_with("Combo"):
					var rgb := line.substr(line.find(":") + 1).split(",")
					if rgb.size() >= 3:
						bm.combo_colours.append(Color8(rgb[0].to_int(), rgb[1].to_int(), rgb[2].to_int()))
	if bm.ar < 0.0:
		bm.ar = bm.od
	bm.timing.sort_custom(func(a, b): return a["t"] < b["t"] or (a["t"] == b["t"] and a["unin"] and not b["unin"]))
	bm.objects.sort_custom(func(a, b): return a["t"] < b["t"])
	_compute_slider_ends(bm)
	return bm


static func _kv(bm: OsuBeatmap, key: String, val: String) -> void:
	match key:
		"AudioFilename": bm.audio_file = val
		"AudioLeadIn": bm.audio_lead_in = val.to_int()
		"PreviewTime": bm.preview_time = val.to_int()
		"Mode": bm.mode = val.to_int()
		"Title": bm.title = val
		"TitleUnicode": bm.title_unicode = val
		"Artist": bm.artist = val
		"ArtistUnicode": bm.artist_unicode = val
		"Creator": bm.creator = val
		"Version": bm.version = val
		"Source": bm.source = val
		"Tags": bm.tags = val
		"BeatmapID": bm.map_id = val.to_int()
		"BeatmapSetID": bm.set_id = val.to_int()
		"HPDrainRate": bm.hp = val.to_float()
		"CircleSize": bm.cs = val.to_float()
		"OverallDifficulty": bm.od = val.to_float()
		"ApproachRate": bm.ar = val.to_float()
		"SliderMultiplier": bm.slider_mult = val.to_float()
		"SliderTickRate": bm.slider_tick = val.to_float()


static func _event(bm: OsuBeatmap, line: String) -> void:
	var p := line.split(",")
	if p.size() < 3:
		return
	var kind := p[0].strip_edges()
	if (kind == "0") and bm.bg_file == "":
		bm.bg_file = p[2].strip_edges().trim_prefix("\"").trim_suffix("\"").replace("\\", "/")
	elif kind == "2" or kind == "Break":
		bm.breaks.append([p[1].to_float(), p[2].to_float()])


static func _timing(bm: OsuBeatmap, line: String) -> void:
	var p := line.split(",")
	if p.size() < 2:
		return
	var tp := {
		"t": p[0].to_float(),
		"beat": p[1].to_float(),
		"meter": p[2].to_int() if p.size() > 2 else 4,
		"unin": (p[6].to_int() == 1) if p.size() > 6 else (p[1].to_float() > 0.0),
		"kiai": ((p[7].to_int() & 1) == 1) if p.size() > 7 else false,
	}
	bm.timing.append(tp)


static func _hit_object(bm: OsuBeatmap, line: String) -> void:
	var p := line.split(",")
	if p.size() < 4:
		return
	var t := p[2].to_float()
	var type := p[3].to_int()
	var o := {"t": t, "type": OsuBeatmap.CIRCLE, "end": t, "nc": (type & 4) != 0,
		"slides": 1, "length": 0.0, "x": p[0].to_float(), "y": p[1].to_float()}
	if type & 2:
		o["type"] = OsuBeatmap.SLIDER
		if p.size() > 7:
			o["slides"] = maxi(p[6].to_int(), 1)
			o["length"] = p[7].to_float()
	elif type & 8:
		o["type"] = OsuBeatmap.SPINNER
		if p.size() > 5:
			o["end"] = maxf(p[5].to_float(), t)
	elif type & 128:
		o["type"] = OsuBeatmap.HOLD
		if p.size() > 5:
			o["end"] = maxf(p[5].split(":")[0].to_float(), t)
	bm.objects.append(o)


static func _compute_slider_ends(bm: OsuBeatmap) -> void:
	var beat := 500.0
	var sv := 1.0
	var ti := 0
	var n := bm.timing.size()
	for o in bm.objects:
		var t: float = o["t"]
		while ti < n and bm.timing[ti]["t"] <= t + 0.5:
			var tp: Dictionary = bm.timing[ti]
			if tp["unin"]:
				if tp["beat"] > 0.0:
					beat = tp["beat"]
				sv = 1.0
			else:
				var bl: float = tp["beat"]
				sv = clampf(-100.0 / bl, 0.1, 10.0) if bl < 0.0 else 1.0
			ti += 1
		if o["type"] == OsuBeatmap.SLIDER:
			var vel := bm.slider_mult * 100.0 * sv
			var dur: float = o["length"] / maxf(vel, 0.001) * beat * o["slides"]
			o["end"] = t + maxf(dur, 0.0)
		o["sv"] = sv
		o["beat"] = beat
