class_name DemoMap
extends RefCounted
## Builds a built-in demo beatmap (synthesised music + .osu) so the game is
## playable without importing anything. Exercises circles, sliders, streams
## and spinners so every gamemode shows up.

const BPM := 150.0
const OFFSET := 1.0
const RATE := 22050


static func ensure(dir: String) -> String:
	var osu_path := dir.path_join("OsuDash - Tutorial (OsuDash) [Demo].osu")
	var hard_path := dir.path_join("OsuDash - Tutorial (OsuDash) [Hard].osu")
	if FileAccess.file_exists(osu_path) and FileAccess.file_exists(hard_path) and FileAccess.file_exists(dir.path_join("audio.wav")):
		return osu_path
	DirAccess.make_dir_recursive_absolute(dir)
	var objs := _pattern()
	var f := FileAccess.open(osu_path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(_osu_text(objs, "Demo", 6))
	f.close()
	var f2 := FileAccess.open(hard_path, FileAccess.WRITE)
	if f2:
		f2.store_string(_osu_text(_pattern_hard(), "Hard", 8))
		f2.close()
	_write_audio(dir.path_join("audio.wav"), objs)
	return osu_path


## Denser difficulty on the same song: streams, triplets, slider chains.
static func _pattern_hard() -> Array:
	var b := _beat()
	var res: Array = []
	var bar := func(n: int) -> float: return OFFSET + n * 4.0 * b
	for n in range(2, 6):   # 1/2 taps
		for q in 8:
			if q != 7:
				res.append([bar.call(n) + q * 0.5 * b, 0, 0])
	for n in range(6, 10):  # 1/4 streams + gaps (ufo / spider)
		for q in 8:
			res.append([bar.call(n) + q * 0.25 * b, 0, 0])
		res.append([bar.call(n) + 2.5 * b, 0, 0])
		res.append([bar.call(n) + 3.0 * b, 0, 0])
	for n in range(10, 14):  # slider chains (ship / wave)
		res.append([bar.call(n), 1, 0.75])
		res.append([bar.call(n) + 1.0 * b, 1, 0.75])
		res.append([bar.call(n) + 2.0 * b, 1, 1.5])
	res.append([bar.call(14), 2, 3.0])
	for n in range(15, 19):  # triplets
		for q in [0.0, 0.25, 0.5, 1.0, 2.0, 2.25, 2.5, 3.0]:
			res.append([bar.call(n) + q * b, 0, 0])
	for n in range(19, 23):  # 1/1 jumps (ball)
		for q in 4:
			res.append([bar.call(n) + q * b, 0, 0])
	for n in range(23, 28):  # kiai streams + sliders
		for q in 6:
			res.append([bar.call(n) + q * 0.25 * b, 0, 0])
		res.append([bar.call(n) + 2.0 * b, 1, 1.0])
		res.append([bar.call(n) + 3.5 * b, 0, 0])
	for n in range(28, 32):
		res.append([bar.call(n), 1, 1.5])
		res.append([bar.call(n) + 2.0 * b, 0, 0])
		res.append([bar.call(n) + 2.5 * b, 0, 0])
		res.append([bar.call(n) + 3.0 * b, 0, 0])
	for n in range(32, 36):
		for q in 8:
			res.append([bar.call(n) + q * 0.5 * b, 0, 0])
	res.append([bar.call(36), 0, 0])
	return res


static func _beat() -> float:
	return 60.0 / BPM


## returns Array of [time_s, type(0 circle,1 slider,2 spinner), beats_len]
static func _pattern() -> Array:
	var b := _beat()
	var res: Array = []
	var bar := func(n: int) -> float: return OFFSET + n * 4.0 * b
	# bars 2-7: quarter notes, some gaps (cube)
	for n in range(2, 8):
		for q in [0, 1, 2, 3]:
			if n % 2 == 1 and q == 3:
				continue
			res.append([bar.call(n) + q * b, 0, 0])
	# bars 8-11: sliders + circles (robot / cube holds)
	for n in range(8, 12):
		res.append([bar.call(n), 1, 1.0])
		res.append([bar.call(n) + 1.5 * b, 0, 0])
		res.append([bar.call(n) + 2.0 * b, 1, 1.5])
	# bars 12-15: long sliders and a spinner (ship)
	for n in range(12, 15):
		res.append([bar.call(n), 1, 2.0])
		res.append([bar.call(n) + 2.5 * b, 0, 0])
		res.append([bar.call(n) + 3.0 * b, 1, 0.75])
	res.append([bar.call(15), 2, 3.0])
	# bars 16-19: 1/4 bursts (wave / ufo)
	for n in range(16, 20):
		for s in 5:
			res.append([bar.call(n) + s * 0.25 * b, 0, 0])
		res.append([bar.call(n) + 2.0 * b, 0, 0])
		res.append([bar.call(n) + 3.0 * b, 0, 0])
	# bars 20-23: half notes alternating (ball / spider)
	for n in range(20, 24):
		for q in [0.0, 1.0, 1.5, 2.5, 3.0]:
			res.append([bar.call(n) + q * b, 0, 0])
	# bars 24-27 (kiai): mixed
	for n in range(24, 28):
		res.append([bar.call(n), 0, 0])
		res.append([bar.call(n) + 0.5 * b, 0, 0])
		res.append([bar.call(n) + 1.0 * b, 1, 1.0])
		res.append([bar.call(n) + 2.5 * b, 0, 0])
		res.append([bar.call(n) + 3.0 * b, 0, 0])
		res.append([bar.call(n) + 3.5 * b, 0, 0])
	# bars 28-31: long holds again
	for n in range(28, 31):
		res.append([bar.call(n), 1, 1.5])
		res.append([bar.call(n) + 2.0 * b, 1, 1.5])
	res.append([bar.call(31), 2, 2.0])
	# bars 32-35: quarter notes finale
	for n in range(32, 36):
		for q in [0, 1, 2, 3]:
			res.append([bar.call(n) + q * b, 0, 0])
	res.append([bar.call(36), 0, 0])
	return res


static func _osu_text(objs: Array, diff: String, od: int) -> String:
	var b := _beat()
	var lines := PackedStringArray()
	lines.append("osu file format v14")
	lines.append("")
	lines.append("[General]")
	lines.append("AudioFilename: audio.wav")
	lines.append("AudioLeadIn: 0")
	lines.append("PreviewTime: %d" % int((OFFSET + 24 * 4 * b) * 1000.0))
	lines.append("Mode: 0")
	lines.append("")
	lines.append("[Metadata]")
	lines.append("Title:Tutorial")
	lines.append("TitleUnicode:Tutorial")
	lines.append("Artist:OsuDash")
	lines.append("ArtistUnicode:OsuDash")
	lines.append("Creator:OsuDash")
	lines.append("Version:" + diff)
	lines.append("")
	lines.append("[Difficulty]")
	lines.append("HPDrainRate:5")
	lines.append("CircleSize:4")
	lines.append("OverallDifficulty:%d" % od)
	lines.append("ApproachRate:8")
	lines.append("SliderMultiplier:1.4")
	lines.append("SliderTickRate:1")
	lines.append("")
	lines.append("[Events]")
	lines.append("")
	lines.append("[TimingPoints]")
	lines.append("%d,%s,4,2,0,60,1,0" % [int(OFFSET * 1000.0), str(b * 1000.0)])
	lines.append("%d,-100,4,2,0,70,0,1" % int((OFFSET + 24 * 4 * b) * 1000.0))
	lines.append("%d,-100,4,2,0,60,0,0" % int((OFFSET + 28 * 4 * b) * 1000.0))
	lines.append("")
	lines.append("[HitObjects]")
	var x := 100
	for o in objs:
		var t := int(roundf(o[0] * 1000.0))
		x = 60 + (x + 97) % 380
		match int(o[1]):
			0:
				lines.append("%d,192,%d,1,0,0:0:0:0:" % [x, t])
			1:
				var length: float = 140.0 * o[2]
				lines.append("%d,192,%d,2,0,L|%d:100,1,%s" % [x, t, x + 100, str(length)])
			2:
				var e := int(roundf((o[0] + o[2] * b) * 1000.0))
				lines.append("256,192,%d,12,0,%d,0:0:0:0:" % [t, e])
	return "\n".join(lines) + "\n"


static func _write_audio(path: String, objs: Array) -> void:
	var b := _beat()
	var total := OFFSET + 38 * 4 * b + 2.0
	var n := int(total * RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	buf.fill(0.0)
	var chords := [[57, 60, 64], [53, 57, 60], [48, 52, 55], [55, 59, 62]]
	var beats := int((total - OFFSET) / b)
	for i in beats:
		var t := OFFSET + i * b
		var bar := i / 4
		if bar < 1 or bar > 37:
			continue
		_kick(buf, t)
		if i % 2 == 1:
			_snare(buf, t)
		_hat(buf, t + b * 0.5)
		var ch: Array = chords[bar % 4]
		_bass(buf, t, b * 0.95, ch[0] - 12)
		if bar >= 24 and bar < 28:
			_hat(buf, t + b * 0.25)
			_hat(buf, t + b * 0.75)
	# melodic plucks on every object so the osu! timing is audible
	var scale := [69, 72, 74, 76, 79, 81]
	var k := 0
	for o in objs:
		var t: float = o[0]
		var note: int = scale[k % scale.size()]
		k += 1
		match int(o[1]):
			0:
				_pluck(buf, t, 0.18, note, 0.22)
			1:
				_pad(buf, t, o[2] * b, note, 0.14)
			2:
				_sweep(buf, t, o[2] * b)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in n:
		var v := clampf(buf[i] * 0.8, -1.0, 1.0)
		bytes.encode_s16(i * 2, int(v * 32000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = bytes
	wav.save_to_wav(path)


static func _freq(midi: float) -> float:
	return 440.0 * pow(2.0, (midi - 69.0) / 12.0)


static func _kick(buf: PackedFloat32Array, t: float) -> void:
	var s0 := int(t * RATE)
	var len := int(0.22 * RATE)
	var ph := 0.0
	for i in len:
		var idx := s0 + i
		if idx >= buf.size():
			break
		var tt := float(i) / RATE
		var f := 45.0 + 110.0 * exp(-tt * 30.0)
		ph += TAU * f / RATE
		buf[idx] += sin(ph) * exp(-tt * 14.0) * 0.9


static func _snare(buf: PackedFloat32Array, t: float) -> void:
	var s0 := int(t * RATE)
	var len := int(0.16 * RATE)
	var r := RandomNumberGenerator.new()
	r.seed = s0
	for i in len:
		var idx := s0 + i
		if idx >= buf.size():
			break
		var tt := float(i) / RATE
		buf[idx] += (r.randf() * 2.0 - 1.0) * exp(-tt * 22.0) * 0.35 + sin(TAU * 190.0 * tt) * exp(-tt * 30.0) * 0.25


static func _hat(buf: PackedFloat32Array, t: float) -> void:
	var s0 := int(t * RATE)
	var len := int(0.05 * RATE)
	var r := RandomNumberGenerator.new()
	r.seed = s0 + 7
	var prev := 0.0
	for i in len:
		var idx := s0 + i
		if idx >= buf.size():
			break
		var tt := float(i) / RATE
		var nz := r.randf() * 2.0 - 1.0
		var hp := nz - prev
		prev = nz
		buf[idx] += hp * exp(-tt * 70.0) * 0.12


static func _bass(buf: PackedFloat32Array, t: float, dur: float, midi: int) -> void:
	var s0 := int(t * RATE)
	var len := int(dur * RATE)
	var f := _freq(midi)
	for i in len:
		var idx := s0 + i
		if idx >= buf.size():
			break
		var tt := float(i) / RATE
		var ph := fmod(tt * f, 1.0)
		var saw := ph * 2.0 - 1.0
		buf[idx] += saw * 0.12 * minf(1.0, tt * 200.0) * exp(-tt * 3.0)


static func _pluck(buf: PackedFloat32Array, t: float, dur: float, midi: int, vol: float) -> void:
	var s0 := int(t * RATE)
	var len := int(dur * RATE)
	var f := _freq(midi)
	for i in len:
		var idx := s0 + i
		if idx >= buf.size():
			break
		var tt := float(i) / RATE
		var sq := 1.0 if fmod(tt * f, 1.0) < 0.5 else -1.0
		buf[idx] += (sin(TAU * f * tt) * 0.7 + sq * 0.3) * vol * exp(-tt * 18.0)


static func _pad(buf: PackedFloat32Array, t: float, dur: float, midi: int, vol: float) -> void:
	var s0 := int(t * RATE)
	var len := int(dur * RATE)
	var f := _freq(midi)
	for i in len:
		var idx := s0 + i
		if idx >= buf.size():
			break
		var tt := float(i) / RATE
		var env := minf(1.0, tt * 60.0) * minf(1.0, (dur - tt) * 20.0)
		var vib := sin(TAU * 5.5 * tt) * 0.004
		buf[idx] += (sin(TAU * f * tt * (1.0 + vib)) + 0.35 * sin(TAU * f * 2.0 * tt)) * vol * env


static func _sweep(buf: PackedFloat32Array, t: float, dur: float) -> void:
	var s0 := int(t * RATE)
	var len := int(dur * RATE)
	var ph := 0.0
	for i in len:
		var idx := s0 + i
		if idx >= buf.size():
			break
		var tt := float(i) / RATE
		var f := 300.0 + 900.0 * (tt / dur)
		ph += TAU * f / RATE
		var env := minf(1.0, tt * 20.0) * minf(1.0, (dur - tt) * 10.0)
		buf[idx] += sin(ph) * 0.12 * env
