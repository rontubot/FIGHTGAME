extends SceneTree
## Recorta e iguala las voces y respiraciones de los luchadores a partir de grabaciones REALES CC0 (ver audio/CREDITS.md).
## Uso: godot --headless --path . -s models/_originales_mixamo/hornear_voces.gd -- <carpeta con los .ogg de Freesound, por id>
const OUT := "res://audio/voices/"
## grupo -> [nivel en dB, [[id, inicio s, duración s], ...]]
const CUTS := {
	# Protagonista: hombre de 35 años; esfuerzos soplados y cortos
	"joven_exert_light": [-22.0, [["718967", 6.64, 0.24], ["718967", 8.78, 0.32], ["718967", 11.06, 0.20], ["718967", 12.14, 0.28], ["718967", 20.84, 0.32]]],
	"joven_exert_heavy": [-19.0, [["718967", 1.80, 0.26], ["718967", 3.68, 0.34], ["718967", 14.64, 0.28], ["718967", 15.90, 0.30], ["718967", 22.06, 0.22], ["718967", 23.28, 0.26], ["718967", 25.92, 0.24]]],
	"joven_pain_light": [-19.0, [["327839", 5.56, 0.26], ["327839", 13.56, 0.18], ["327839", 14.22, 0.28], ["327839", 15.02, 0.26], ["327839", 16.60, 0.22], ["327839", 27.02, 0.20], ["327839", 29.72, 0.28]]],
	"joven_pain_heavy": [-17.0, [["327839", 7.94, 0.46], ["327839", 17.90, 0.36], ["327839", 27.78, 0.34], ["327839", 28.68, 0.32], ["327839", 31.52, 0.38]]],
	"joven_pain_ko": [-16.0, [["327839", 19.88, 0.78], ["327839", 30.28, 0.78], ["327839", 33.72, 0.62]]],
	# Rival de 45 años
	"duro_exert_light": [-22.0, [["511023", 2.06, 0.24], ["511023", 3.94, 0.24], ["511023", 7.70, 0.22], ["511023", 20.40, 0.24], ["511023", 27.90, 0.24], ["511023", 28.64, 0.28]]],
	"duro_exert_heavy": [-19.0, [["511023", 0.54, 0.28], ["511023", 5.36, 0.26], ["511023", 9.06, 0.32], ["511023", 11.48, 0.28], ["511023", 13.74, 0.28], ["511023", 18.26, 0.28], ["511023", 22.28, 0.30], ["511023", 23.50, 0.30]]],
	"duro_pain_light": [-19.0, [["327840", 1.80, 0.38], ["327840", 4.10, 0.38], ["327840", 10.38, 0.34], ["327840", 14.08, 0.26], ["327840", 21.92, 0.30], ["327840", 22.56, 0.28]]],
	"duro_pain_heavy": [-17.0, [["327840", 6.12, 0.40], ["327840", 7.82, 0.70], ["327840", 15.66, 0.62], ["327840", 18.82, 0.62], ["327840", 20.38, 0.72], ["327840", 30.24, 0.54]]],
	"duro_pain_ko": [-16.0, [["327840", 11.98, 1.18], ["327840", 25.66, 0.96], ["327840", 28.20, 1.00]]],
	# Rival de 65 años (jefes y veteranos)
	"veterano_pain_light": [-19.0, [["327837", 9.36, 0.52], ["327837", 10.36, 0.52], ["327837", 17.72, 0.52], ["327838", 1.36, 0.56], ["327838", 12.42, 0.58], ["327838", 39.18, 0.40], ["327838", 40.88, 0.44]]],
	"veterano_pain_heavy": [-17.0, [["327837", 2.78, 0.62], ["327837", 4.78, 0.86], ["327837", 7.16, 0.74], ["327838", 3.74, 0.70], ["327838", 5.72, 0.88], ["327838", 16.86, 0.84], ["327838", 35.94, 0.62]]],
	"veterano_pain_ko": [-16.0, [["327837", 11.26, 1.06], ["327838", 8.00, 1.12], ["327838", 9.88, 1.46], ["327838", 43.64, 1.20], ["327838", 47.16, 1.26]]],
	# Frases de los rivales
	"line_threat": [-18.0, [["844727", 0.34, 1.46], ["844732", 0.26, 2.12], ["844733", 0.40, 2.36], ["849235", 0.12, 2.36], ["856155", 0.14, 1.32], ["863410", 0.20, 2.18], ["866629", 0.26, 1.70], ["867188", 0.82, 4.0]]],
	"line_charge": [-17.0, [["822676", 0.16, 1.98], ["844206", 0.18, 1.96], ["844208", 0.30, 0.86], ["844725", 0.24, 1.06], ["873713", 0.0, 2.14]]],
	"line_shove": [-17.0, [["826398", 0.0, 1.46], ["844208", 1.42, 0.66], ["844740", 0.02, 1.50], ["866516", 0.0, 2.48]]],
	"line_hurt": [-18.5, [["844741", 0.30, 2.04], ["848383", 0.10, 0.72], ["848611", 0.10, 1.06], ["856158", 0.26, 2.38], ["863405", 0.0, 1.60]]],
	"line_player": [-19.0, [["256635", 0.18, 0.90], ["256635", 2.18, 0.84], ["256635", 5.62, 0.78]]],
	# Respiración: dos bucles del mismo hombre (jadeo y recuperación), resoplidos de rival e inhalación
	"breath_exhausted_loop": [-22.0, [["538870", 0.06, 12.84]]],
	"breath_heavy_loop": [-22.0, [["538870", 13.40, 7.75]]],
	"breath_rival": [-23.0, [["767046", 7.95, 1.70], ["767046", 10.25, 2.10], ["767046", 12.60, 1.15], ["767046", 13.95, 1.45], ["767046", 15.95, 1.95]]],
	"breath_in": [-26.0, [["320258", 9.30, 0.80]]],
}
var _cache := {}
var _sr := 44100.0

func _decode(p: String) -> PackedFloat32Array:
	if _cache.has(p): return _cache[p]
	var st := AudioStreamOggVorbis.load_from_file(p); var pb := st.instantiate_playback(); pb.start(0.0)
	var o := PackedFloat32Array(); var n := int(st.get_length() * _sr)
	while o.size() < n:
		var b := pb.mix_audio(1.0, 4096)
		if b.is_empty(): break
		for v in b: o.append((v.x + v.y) * 0.5)
	_cache[p] = o
	return o

func _init() -> void:
	var dir: String = OS.get_cmdline_user_args()[0]; _sr = AudioServer.get_mix_rate()
	DirAccess.make_dir_recursive_absolute(OUT)
	for g: String in CUTS:
		var loop := g.ends_with("_loop"); var k := 0
		for c: Array in CUTS[g][1]:
			k += 1
			var x := _decode("%s/%s.ogg" % [dir, c[0]])
			var pre := 0.0 if loop else 0.035; var post := 0.0 if loop else 0.14; var xf := int(0.45 * _sr) if loop else 0
			var a := maxi(0, int((float(c[1]) - pre) * _sr)); var n := mini(x.size() - a, int((float(c[2]) + pre + post) * _sr) + xf)
			var y := PackedFloat32Array(); y.resize(n); var hp := 1.0 - exp(-TAU * 95.0 / _sr); var d1 := 0.0; var d2 := 0.0
			for i in n:
				d1 += (x[a + i] - d1) * hp; var v := x[a + i] - d1; d2 += (v - d2) * hp; y[i] = v - d2
			if loop:
				n -= xf
				for i in xf:
					var u := float(i) / xf; y[i] = y[i] * sin(u * PI * 0.5) + y[n + i] * cos(u * PI * 0.5)
			# Nivel medio de las partes con sonido (ventanas de 20 ms a menos de 20 dB de la más fuerte)
			var w := int(_sr * 0.02); var e := PackedFloat32Array(); var top := 0.0
			for i in n / w:
				var s := 0.0
				for j in range(i * w, (i + 1) * w): s += y[j] * y[j]
				e.append(s / w); top = maxf(top, s / w)
			var sum := 0.0; var cnt := 0
			for s in e:
				if s > top * 0.01: sum += s; cnt += 1
			var gain := db_to_linear(float(CUTS[g][0])) / sqrt(sum / maxi(1, cnt) + 1e-12)
			var by := PackedByteArray(); by.resize(n * 2); var pk := 0.0
			for i in n:
				var env := 1.0 if loop else minf(1.0, i / (0.012 * _sr)) * smoothstep(0.0, 1.0, (n - i) / (0.13 * _sr))
				var v := y[i] * gain * env; pk = maxf(pk, absf(v))
				if absf(v) > 0.7: v = signf(v) * (0.7 + 0.28 * tanh((absf(v) - 0.7) / 0.28))
				by.encode_s16(i * 2, int(v * 32767))
			var wav := AudioStreamWAV.new(); wav.format = AudioStreamWAV.FORMAT_16_BITS; wav.mix_rate = int(_sr); wav.data = by
			var name := g if loop else "%s_%02d" % [g, k]
			wav.save_to_wav(OUT + name + ".wav"); print("%-26s %.2f s  ganancia %.0f dB  pico %.2f" % [name, n / _sr, linear_to_db(gain), pk])
	quit()
