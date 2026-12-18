class_name Sfx
extends RefCounted
## Tiny synthesised sound effects (no external assets).

const RATE := 22050


static func _make(buf: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(buf.size() * 2)
	for i in buf.size():
		bytes.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	return w


static func click() -> AudioStreamWAV:
	var n := int(0.06 * RATE)
	var b := PackedFloat32Array()
	b.resize(n)
	for i in n:
		var t := float(i) / RATE
		b[i] = sin(TAU * 900.0 * t) * exp(-t * 70.0) * 0.5 + sin(TAU * 1800.0 * t) * exp(-t * 120.0) * 0.2
	return _make(b)


static func hit() -> AudioStreamWAV:
	var n := int(0.05 * RATE)
	var b := PackedFloat32Array()
	b.resize(n)
	var r := RandomNumberGenerator.new()
	r.seed = 3
	for i in n:
		var t := float(i) / RATE
		b[i] = (r.randf() * 2.0 - 1.0) * exp(-t * 90.0) * 0.35 + sin(TAU * 2200.0 * t) * exp(-t * 60.0) * 0.25
	return _make(b)


static func explode() -> AudioStreamWAV:
	var n := int(0.7 * RATE)
	var b := PackedFloat32Array()
	b.resize(n)
	var r := RandomNumberGenerator.new()
	r.seed = 11
	var lp := 0.0
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		var nz := r.randf() * 2.0 - 1.0
		var k := 0.25 + 0.6 * exp(-t * 6.0)
		lp += (nz - lp) * k
		ph += TAU * (60.0 + 140.0 * exp(-t * 18.0)) / RATE
		b[i] = lp * exp(-t * 5.5) * 0.9 + sin(ph) * exp(-t * 9.0) * 0.6
	return _make(b)


static func checkpoint() -> AudioStreamWAV:
	var n := int(0.18 * RATE)
	var b := PackedFloat32Array()
	b.resize(n)
	for i in n:
		var t := float(i) / RATE
		var f := 880.0 if t < 0.07 else 1320.0
		b[i] = sin(TAU * f * t) * exp(-fmod(t, 0.07) * 25.0) * 0.35
	return _make(b)


static func complete() -> AudioStreamWAV:
	var n := int(1.6 * RATE)
	var b := PackedFloat32Array()
	b.resize(n)
	var notes := [72, 76, 79, 84, 88]
	for k in notes.size():
		var f := 440.0 * pow(2.0, (notes[k] - 69.0) / 12.0)
		var s0 := int(k * 0.09 * RATE)
		for i in range(s0, n):
			var t := float(i - s0) / RATE
			b[i] += (sin(TAU * f * t) + 0.3 * sin(TAU * f * 2.0 * t)) * exp(-t * 2.5) * 0.16
	return _make(b)
