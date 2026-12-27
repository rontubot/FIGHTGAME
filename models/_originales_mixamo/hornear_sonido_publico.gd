extends SceneTree
## Corta y mezcla el público de La Jaula a partir de grabaciones REALES CC0 (ver audio/CREDITS.md). Sin eco ni voces sintetizadas.
## Uso: godot --headless --path . -s models/_originales_mixamo/hornear_sonido_publico.gd -- <nombre> <carpeta_con_wav_44100_estereo>
const SR := 44100
const OUT := 32000
## Cada capa: [grabación, inicio s, retraso s, tono, volumen dB, balance -1..1, corte de agudos Hz (0 = ninguno)]
const MIX := {
	"murmullo_loop": {"len": 16.0, "db": -23.0, "capas": [["deporte", 7.5, 0.0, 1.0, 0.0, -0.45, 0], ["silbidos", 8.0, 0.0, 0.96, -2.0, 0.45, 0]]},
	"euforia_loop": {"len": 11.5, "db": -17.0, "capas": [["riot", 1.6, 0.0, 1.0, 0.0, 0.0, 0], ["silbidos", 13.0, 0.0, 1.03, 0.0, -0.4, 0], ["deporte", 18.0, 0.0, 0.98, -1.0, 0.4, 0]]},
	"ovacion_01": {"len": 4.2, "db": -16.0, "capas": [["largo", 0.55, 0.0, 1.0, 0.0, -0.25, 0], ["silbidos", 17.8, 0.05, 1.0, -7.0, 0.5, 0]]},
	"ovacion_02": {"len": 4.0, "db": -16.0, "capas": [["largo", 15.4, 0.0, 1.0, 0.0, 0.25, 0], ["deporte", 19.2, 0.05, 1.04, -7.0, -0.5, 0]]},
	"ovacion_03": {"len": 4.2, "db": -16.0, "capas": [["largo", 55.6, 0.0, 1.0, 0.0, -0.1, 0], ["silbidos", 24.0, 0.05, 1.05, -8.0, 0.5, 0]]},
	"epico_01": {"len": 7.0, "db": -14.5, "capas": [["largo", 0.55, 0.0, 1.0, 0.0, -0.4, 0], ["fool", 0.4, 0.1, 1.0, -1.0, 0.4, 0], ["riot", 2.0, 0.0, 1.0, -6.0, 0.0, 0]]},
	"epico_02": {"len": 6.5, "db": -14.5, "capas": [["largo", 21.6, 0.0, 1.0, 0.0, 0.4, 0], ["largo", 55.6, 0.12, 0.97, -1.0, -0.4, 0], ["fool", 8.0, 0.0, 1.03, -4.0, 0.0, 0]]},
	"uuh_01": {"len": 1.9, "db": -17.0, "capas": [["largo", 34.9, 0.0, 0.95, 0.0, 0.0, 3800]]},
	"uuh_02": {"len": 1.8, "db": -17.0, "capas": [["largo", 41.4, 0.0, 0.95, 0.0, 0.0, 3800]]},
	"uuh_03": {"len": 1.7, "db": -17.0, "capas": [["largo", 63.0, 0.0, 0.95, 0.0, 0.0, 3800]]},
	"lamento_01": {"len": 4.2, "db": -17.0, "capas": [["largo", 34.9, 0.0, 0.84, 0.0, 0.0, 3000]]},
}
func _init() -> void:
	var a := OS.get_cmdline_user_args(); var m: Dictionary = MIX[a[0]]; var loop := a[0].ends_with("_loop")
	var xf := int(1.5 * OUT) if loop else 0
	var n := int(float(m["len"]) * OUT); var L := PackedFloat32Array(); var R := PackedFloat32Array(); L.resize(n + xf); R.resize(n + xf)
	for c: Array in m["capas"]:
		var b := FileAccess.get_file_as_bytes("%s/%s.wav" % [a[1], c[0]]); var tot := (b.size() - 44) / 4
		var s0 := int(float(c[1]) * SR)
		if not loop:
			# Arranca en el instante más callado justo antes de la reacción, para no cortar un grito por la mitad
			var best := INF; var at := s0; var w := SR / 25
			for k in range(-8, 6):
				var e := 0.0; var q := maxi(0, s0 + k * w)
				for i in range(q, q + w, 4): e += absf(b.decode_s16(44 + i * 4))
				if e < best: best = e; at = q
			s0 = at
		var step := float(c[3]) * SR / OUT; var g := db_to_linear(float(c[4])); var pan := float(c[5]); var gl := g * minf(1.0, 1.0 - pan * 0.8); var gr := g * minf(1.0, 1.0 + pan * 0.8)
		var lp := 1.0 if int(c[6]) == 0 else 1.0 - exp(-TAU * float(c[6]) / OUT); var hp := 1.0 - exp(-TAU * 85.0 / OUT)
		var yl := 0.0; var yr := 0.0; var dl := 0.0; var dr := 0.0; var off := int(float(c[2]) * OUT); var sum := 0.0; var buf := PackedVector2Array()
		for i in range(0, n + xf - off):
			var x := s0 + i * step; var j := int(x); var f := x - j
			if j + 1 >= tot: break
			var vl := lerpf(b.decode_s16(44 + j * 4), b.decode_s16(48 + j * 4), f) / 32768.0; var vr := lerpf(b.decode_s16(46 + j * 4), b.decode_s16(50 + j * 4), f) / 32768.0
			yl += (vl - yl) * lp; yr += (vr - yr) * lp; dl += (yl - dl) * hp; dr += (yr - dr) * hp
			buf.append(Vector2(yl - dl, yr - dr)); sum += (yl - dl) * (yl - dl)
		if buf.size() < n + xf - off: print("AVISO: ", c[0], " se acaba a los ", snappedf(buf.size() / float(OUT), 0.1), " s")
		var norm := 1.0 / sqrt(sum / buf.size() + 1e-9)
		for i in buf.size():
			var edge := 1.0 if loop else minf(1.0, float(buf.size() - i) / (0.6 * OUT))
			L[i + off] += buf[i].x * norm * gl * edge; R[i + off] += buf[i].y * norm * gr * edge
	# Bucle: la cola se funde (potencia constante) con el principio, sin clic ni hueco
	for i in xf:
		var u := float(i) / xf; var up := sin(u * PI * 0.5); var dn := cos(u * PI * 0.5)
		L[i] = L[i] * up + L[n + i] * dn; R[i] = R[i] * up + R[n + i] * dn
	var e2 := 0.0
	for i in n: e2 += (L[i] * L[i] + R[i] * R[i]) * 0.5
	var g2 := db_to_linear(float(m["db"])) / sqrt(e2 / n + 1e-9); var by := PackedByteArray(); by.resize(n * 4); var pk := 0.0; var clip := 0
	for i in n:
		var env := 1.0 if loop else minf(1.0, i / (0.02 * OUT)) * smoothstep(0.0, 1.0, float(n - i) / (n * 0.45))
		var l := L[i] * g2 * env; var r := R[i] * g2 * env; pk = maxf(pk, maxf(absf(l), absf(r)))
		# Limitador suave solo por encima de 0,7
		if absf(l) > 0.7: l = signf(l) * (0.7 + 0.28 * tanh((absf(l) - 0.7) / 0.28)); clip += 1
		if absf(r) > 0.7: r = signf(r) * (0.7 + 0.28 * tanh((absf(r) - 0.7) / 0.28))
		by.encode_s16(i * 4, int(l * 32767)); by.encode_s16(i * 4 + 2, int(r * 32767))
	var w := AudioStreamWAV.new(); w.format = AudioStreamWAV.FORMAT_16_BITS; w.stereo = true; w.mix_rate = OUT; w.data = by
	print(a[0], " pico ", snappedf(pk, 0.01), " limitado ", snappedf(100.0 * clip / n, 0.01), "% err ", w.save_to_wav("res://audio/crowd/%s.wav" % a[0])); quit()
