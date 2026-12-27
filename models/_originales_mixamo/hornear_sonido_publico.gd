extends SceneTree
## Mezcla el sonido del público a partir de las voces CC0 del juego (HaelDB) más coros, palmas y pisotones sintetizados.
## Uso: godot --headless --path . -s models/_originales_mixamo/hornear_sonido_publico.gd -- <nombre>
const SR := 22050
var L := PackedFloat32Array(); var R := PackedFloat32Array(); var N := 0; var loop := false
var voices: Array[PackedFloat32Array] = []
var rng := RandomNumberGenerator.new()
func _init() -> void: _run.call_deferred()
func _voice(path: String) -> void:
	var b := FileAccess.get_file_as_bytes(path); var p := 12
	while p + 8 < b.size():
		var id := b.slice(p, p + 4).get_string_from_ascii(); var sz := b.decode_u32(p + 4)
		if id == "data":
			var o := PackedFloat32Array(); var peak := 0.001
			for i in range(0, mini(sz, b.size() - p - 8) / 2): var v := b.decode_s16(p + 8 + i * 2) / 32768.0; o.append(v); peak = maxf(peak, absf(v))
			for i in o.size(): o[i] /= peak
			voices.append(o); return
		p += 8 + sz + (sz & 1)
func _put(i: int, l: float, r: float) -> void:
	if loop: i = posmod(i, N)
	elif i < 0 or i >= N: return
	L[i] += l; R[i] += r
## n gritos repartidos en [t0,t1]; `early`>1 los concentra al principio; `lp` = lejanía (0..1, menor = más lejos)
func yells(n: int, t0: float, t1: float, gain: float, p0: float, p1: float, lp: float, early := 1.0) -> void:
	for k in n:
		var v := voices[rng.randi() % voices.size()]; var pitch := rng.randf_range(p0, p1) * 2.0
		var s := int((t0 + pow(rng.randf(), early) * (t1 - t0)) * SR); var pan := rng.randf(); var g := gain * rng.randf_range(0.35, 1.0)
		var gl := g * sqrt(1.0 - pan); var gr := g * sqrt(pan); var y := 0.0; var c := lp * rng.randf_range(0.6, 1.0)
		for i in int((v.size() - 2) / pitch):
			var x := i * pitch; var j := int(x); y += (lerpf(v[j], v[j + 1], x - j) - y) * c
			_put(s + i, y * gl, y * gr)
## Coro de gente diciendo una vocal: fuente glotal de muchas voces filtrada por formantes, en 4 grupos de tamaño de garganta
func vowel(t0: float, dur: float, count: int, f: Array, lo: float, hi: float, bend0: float, bend1: float, gain: float, att := 0.12, breath := 0.25) -> void:
	for g in 5:
		var len := int((dur + 0.5) * SR); var src := PackedFloat32Array(); src.resize(len)
		for v in count / 5:
			var f0 := lerpf(lo, hi, rng.randf()) * (1.7 if rng.randf() < 0.22 else 1.0); var ph := rng.randf(); var st := int(rng.randf() * 0.22 * SR); var d := dur * rng.randf_range(0.65, 1.0)
			var vr := rng.randf_range(4.0, 6.5); var vp := rng.randf() * TAU; var j := rng.randf_range(0.93, 1.07); var amp := rng.randf_range(0.5, 1.0)
			for i in range(st, len):
				var t := float(i - st) / SR
				if t > d: break
				var u := t / d; var e := minf(1.0, t / att) * pow(1.0 - u, 0.8)
				ph = fmod(ph + f0 * j * lerpf(bend0, bend1, u) * (1.0 + 0.012 * sin(vr * TAU * t + vp)) / SR, 1.0)
				src[i] += ((1.0 - ph) * (1.0 - ph) - 0.333) * e * amp + rng.randf_range(-1, 1) * breath * e * amp
		var sc := lerpf(0.90, 1.16, g / 4.0); var pan := lerpf(0.12, 0.88, fmod(g * 0.61, 1.0)); var o := int(t0 * SR); var out := PackedFloat32Array(); out.resize(len)
		for q: Array in f:
			var w := TAU * float(q[0]) * sc / SR; var r := exp(-PI * float(q[1]) / SR); var a1 := 2.0 * r * cos(w); var a2 := -r * r; var k := (1.0 - r) * float(q[2]); var y1 := 0.0; var y2 := 0.0
			for i in len: var y := src[i] * k + a1 * y1 + a2 * y2; y2 = y1; y1 = y; out[i] += y
		for i in len: _put(o + i, out[i] * gain * sqrt(1.0 - pan), out[i] * gain * sqrt(pan))
func claps(n: int, t0: float, t1: float, gain: float, early := 1.0) -> void:
	for k in n:
		var s := int((t0 + pow(rng.randf(), early) * (t1 - t0)) * SR); var w := TAU * rng.randf_range(900, 2100) / SR; var r := 0.93; var y1 := 0.0; var y2 := 0.0; var pan := rng.randf(); var g := gain * rng.randf_range(0.3, 1.0); var a1 := 2.0 * r * cos(w)
		for i in 420:
			var y := rng.randf_range(-1, 1) * exp(-i / 60.0) * 0.12 + a1 * y1 - r * r * y2; y2 = y1; y1 = y
			_put(s + i, y * g * (1.0 - pan), y * g * pan)
func stomp(t: float, gain: float) -> void:
	for h in 14:
		var s := int((t + rng.randf_range(-0.022, 0.022)) * SR); var f := rng.randf_range(48, 92); var pan := rng.randf(); var y := 0.0
		for i in 3600:
			var e := exp(-i / 620.0); y += (rng.randf_range(-1, 1) - y) * 0.06
			var x := (sin(TAU * f * i / SR * (1.0 + 0.5 * exp(-i / 200.0))) * 0.6 + y * 1.4) * e * gain
			_put(s + i, x * (1.0 - pan * 0.6), x * (0.4 + pan * 0.6))
func whistle(t: float, gain: float) -> void:
	var f := rng.randf_range(2000, 2900); var d := rng.randf_range(0.35, 0.7); var ph := 0.0; var pan := rng.randf()
	for i in int(d * SR):
		var u := i / (d * SR); ph += TAU * f * (1.0 + 0.28 * sin(PI * minf(1.0, u * 1.5))) / SR
		var x := (sin(ph) + rng.randf_range(-0.2, 0.2)) * sin(PI * u) * gain; _put(int(t * SR) + i, x * (1.0 - pan), x * pan)
## Aire de la multitud: ruido en banda de voz que respira
func air(gain: float, env: Callable, fc := 620.0) -> void:
	for ch in 2:
		var y1 := 0.0; var y2 := 0.0; var r := exp(-PI * 700.0 / SR); var a1 := 2.0 * r * cos(TAU * fc / SR); var extra := SR if loop else 0
		for i in range(-extra, N):
			var y := rng.randf_range(-1, 1) * (1.0 - r) + a1 * y1 - r * r * y2; y2 = y1; y1 = y
			if i < 0: continue
			var fade := minf(1.0, float(N - i) / (SR * 0.25)) if loop else 1.0
			var x := y * gain * float(env.call(float(i) / SR)) * fade
			if ch == 0: L[i] += x
			else: R[i] += x
func room(buf: PackedFloat32Array, off: int) -> PackedFloat32Array:
	var wet := PackedFloat32Array(); wet.resize(N)
	for dl: int in [1187, 1423, 1613, 1861]:
		var line := PackedFloat32Array(); line.resize(dl + off); var lpv := 0.0; var p := 0
		for pass_i in (2 if loop else 1):
			for i in N:
				var o := line[p]; lpv += (o - lpv) * 0.45; line[p] = buf[i] + lpv * 0.74; p = (p + 1) % line.size()
				if pass_i == (1 if loop else 0): wet[i] += o * 0.25
	for i in N: buf[i] = buf[i] * 0.62 + wet[i] * 0.62
	return buf
func _run() -> void:
	var name: String = OS.get_cmdline_user_args()[0]; rng.seed = hash(name)
	for f in ["aggro_charge_01", "aggro_charge_02", "aggro_charge_03", "aggro_shove_01", "aggro_shove_02", "aggro_threat_01", "aggro_threat_02", "exert_heavy_01", "exert_heavy_02", "exert_heavy_03"]: _voice("res://audio/vocals/%s.wav" % f)
	var A := [[760, 110, 1.0], [1220, 130, 0.7], [2600, 220, 0.22]]; var O := [[430, 90, 1.0], [820, 110, 0.55], [2500, 240, 0.08]]; var E := [[520, 90, 1.0], [1850, 170, 0.5], [2550, 220, 0.25]]
	var secs: float = {"murmullo": 14.0, "euforia": 12.8}.get(name.trim_suffix("_loop"), 3.6)
	if name.begins_with("epico"): secs = 6.0
	if name.begins_with("lamento"): secs = 4.2
	if name.begins_with("uuh"): secs = 2.4
	loop = name.ends_with("_loop"); N = int(secs * SR); L.resize(N); R.resize(N); var peak := 0.86
	if name == "murmullo_loop":
		air(1.6, func(t: float) -> float: return 0.7 + 0.2 * sin(TAU * t / 7.0) + 0.1 * sin(TAU * t / 2.8), 480.0)
		for k in 34: vowel(rng.randf() * secs, rng.randf_range(0.25, 0.8), 5, [O, A, E][k % 3], 95, 185, 1.05, 0.92, 0.10, 0.05)
		yells(70, 0, secs, 0.09, 0.62, 0.95, 0.12); yells(9, 0, secs, 0.13, 0.8, 1.1, 0.30); claps(40, 0, secs, 0.10); peak = 0.55
	elif name == "euforia_loop":
		air(2.4, func(t: float) -> float: return 0.85 + 0.15 * sin(TAU * t / 3.2), 760.0)
		for k in 16:
			var t := k * 0.8; stomp(t, 0.30); stomp(t + 0.2, 0.20) ; claps(70, t + 0.39, t + 0.45, 0.42)
			vowel(t + 0.36, 0.34, 30, E, 130, 235, 1.0, 0.95, 0.42, 0.03)
		yells(230, 0, secs, 0.20, 0.72, 1.25, 0.35); claps(420, 0, secs, 0.16)
		for k in 5: whistle(rng.randf() * secs, 0.05)
		peak = 0.80
	elif name.begins_with("ovacion"):
		air(3.2, func(t: float) -> float: return minf(1.0, t / 0.18) * exp(-t * 0.95), 900.0)
		vowel(0.02, 2.5, 60, A, 135, 265, 0.88, 1.06, 1.3); yells(150, 0.0, 2.3, 0.30, 0.78, 1.35, 0.5, 1.9); claps(520, 0.3, 3.2, 0.34, 1.3)
		for k in 3: whistle(rng.randf_range(0.4, 2.2), 0.08)
	elif name.begins_with("epico"):
		air(4.2, func(t: float) -> float: return minf(1.0, t / 0.25) * (1.0 if t < 2.6 else exp(-(t - 2.6) * 0.95)), 980.0)
		vowel(0.0, 1.1, 50, O, 120, 220, 0.86, 1.30, 1.2, 0.2); vowel(0.55, 4.2, 80, A, 145, 290, 0.92, 1.08, 1.6, 0.18); yells(360, 0.2, 4.6, 0.32, 0.8, 1.45, 0.6, 1.4); claps(1100, 0.8, 5.6, 0.36, 1.1)
		for k in 9: whistle(rng.randf_range(0.6, 4.4), 0.10)
		for k in 12: stomp(0.9 + k * 0.3, 0.25)
		peak = 0.94
	elif name.begins_with("uuh"):
		air(1.8, func(t: float) -> float: return minf(1.0, t / 0.06) * exp(-t * 2.0), 520.0)
		vowel(0.0, 1.55, 65, O, 125, 230, 1.12, 0.80, 1.7, 0.07); yells(34, 0.05, 1.0, 0.16, 0.7, 1.1, 0.3, 1.6)
	elif name.begins_with("lamento"):
		air(2.2, func(t: float) -> float: return minf(1.0, t / 0.2) * exp(-t * 0.9), 460.0)
		vowel(0.0, 3.0, 70, O, 110, 200, 1.10, 0.66, 1.7, 0.16); vowel(0.5, 2.4, 25, A, 110, 190, 1.0, 0.72, 0.7, 0.2); yells(30, 0.3, 2.4, 0.13, 0.6, 0.9, 0.22)
	L = room(L, 0); R = room(R, 37)
	var m := 0.001; var sum := 0.0
	for i in N: m = maxf(m, maxf(absf(L[i]), absf(R[i]))); sum += L[i] * L[i]
	var rms := sqrt(sum / N); var g := minf(3.2 * peak / m, 0.24 * peak / rms); var by := PackedByteArray(); by.resize(N * 4); var rm2 := 0.0
	for i in N:
		var fo := 1.0 if loop else minf(1.0, float(N - i) / (0.35 * SR)); var l := tanh(L[i] * g) * peak * fo; var r := tanh(R[i] * g) * peak * fo
		rm2 += l * l; by.encode_s16(i * 4, int(l * 32000)); by.encode_s16(i * 4 + 2, int(r * 32000))
	var w := AudioStreamWAV.new(); w.format = AudioStreamWAV.FORMAT_16_BITS; w.stereo = true; w.mix_rate = SR; w.data = by
	print(name, " ", secs, "s rms ", snappedf(20.0 * log(sqrt(rm2 / N)) / log(10.0), 0.1), "dB err ", w.save_to_wav("res://audio/crowd/%s.wav" % name)); quit()
