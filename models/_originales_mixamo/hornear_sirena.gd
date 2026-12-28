extends SceneTree
# Sirena de barco sintetizada: fundamental grave con armónicos de metal, ataque lento y eco de bahía
func _init() -> void:
	for v: int in 2:
		var rate: int = 22050; var secs: float = 6.5; var n: int = int(rate * secs)
		var out: PackedFloat32Array = PackedFloat32Array(); out.resize(n)
		var f: float = 87.3 if v == 0 else 73.4; var f2: float = f * 1.335
		var blasts: Array = [[0.05, 2.6]] if v == 0 else [[0.05, 1.1], [1.6, 1.9]]
		for i: int in n:
			var t: float = float(i) / rate; var env: float = 0.0
			for b: Array in blasts:
				var u: float = t - b[0]
				if u > 0.0 and u < b[1] + 0.5: env = maxf(env, minf(u / 0.22, 1.0) * clampf((b[1] + 0.5 - u) / 0.5, 0.0, 1.0))
			if env > 0.0:
				var s: float = 0.0; var bend: float = -0.35 * exp(-t * 9.0)
				for h: int in range(1, 10):
					var a: float = [0, 1.0, 0.85, 0.7, 0.42, 0.33, 0.2, 0.14, 0.09, 0.06][h]
					s += a * sin(TAU * h * (f * t + bend) + h * 0.7) + a * 0.7 * sin(TAU * h * (f2 * t + bend) + h * 1.9)
				s = tanh(s * 0.55) * (1.0 + 0.06 * sin(TAU * 5.3 * t))
				out[i] = s * env * 0.5
		for d: Array in [[0.31, 0.34], [0.53, 0.26], [0.97, 0.20], [1.43, 0.12]]:
			var k: int = int(d[0] * rate); var lp: float = 0.0
			for i: int in range(k, n):
				lp += (out[i - k] - lp) * 0.16
				out[i] += lp * d[1]
		var bytes: PackedByteArray = PackedByteArray(); bytes.resize(n * 2); var pk: float = 0.0
		for x: float in out: pk = maxf(pk, absf(x))
		for i: int in n: bytes.encode_s16(i * 2, int(out[i] / pk * 0.8 * 32767.0 * clampf((n - i) / 6000.0, 0.0, 1.0)))
		var w: AudioStreamWAV = AudioStreamWAV.new(); w.format = AudioStreamWAV.FORMAT_16_BITS; w.mix_rate = rate; w.data = bytes
		w.save_to_wav(OS.get_cmdline_user_args()[0] + "/ship_horn_0%d.wav" % (v + 1))
	quit()
