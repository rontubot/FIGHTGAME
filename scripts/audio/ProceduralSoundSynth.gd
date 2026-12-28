class_name ProceduralSoundSynth
extends RefCounted
## Sintetizador DSP procedural (PCM 16-bit) para atmósfera noir lluviosa, combate, foley y vocalizaciones humanas.
## Genera buffers `AudioStreamWAV` listos en memoria sin depender de archivos externos (100% reemplazables vía `sound_bank.json`).

const SAMPLE_RATE: int = 22050


static func synthesize(sound_id: StringName) -> AudioStreamWAV:
	match sound_id:
		&"rain_loop":
			return _synth_rain_loop()
		&"alley_ambience":
			return _synth_alley_ambience()
		&"neon_hum":
			return _synth_neon_hum()
		&"neon_flicker":
			return _synth_neon_flicker()
		&"electric_spark_a":
			return _synth_electric_spark(0.52, 7101, 1.0)
		&"electric_spark_b":
			return _synth_electric_spark(0.70, 9343, 0.7)
		&"car_pass_wet":
			return _synth_car_pass_wet()
		&"alley_drip":
			return _synth_alley_drip()
		&"footstep_wet":
			return _synth_footstep_wet()
		&"dodge_slip":
			return _synth_whoosh(0.22, 420.0, 1280.0, 520.0, 0.72)
		&"whoosh_light":
			return _synth_whoosh(0.17, 680.0, 1450.0, 320.0, 0.78)
		&"whoosh_heavy":
			return _synth_whoosh(0.29, 240.0, 760.0, 150.0, 0.92)
		&"hit_light":
			return _synth_hit_impact(0.19, 130.0, 48.0, 1650.0, 0.82, 0.25)
		&"hit_heavy":
			return _synth_hit_impact(0.34, 155.0, 34.0, 1250.0, 1.0, 0.48)
		&"hit_block":
			return _synth_hit_impact(0.18, 92.0, 44.0, 620.0, 0.78, 0.10)
		&"hit_counter_lock":
			return _synth_counter_lock()
		&"hit_ko_finisher":
			return _synth_ko_finisher()
		&"shove_impact":
			return _synth_hit_impact(0.24, 108.0, 40.0, 760.0, 0.86, 0.22)
		&"wall_slam":
			return _synth_hit_impact(0.36, 98.0, 28.0, 580.0, 1.0, 0.35)
		&"body_fall_wet":
			return _synth_body_fall_wet()
		&"breath_calm":
			return _synth_breath(0.68, 820.0, 0.32, false)
		&"breath_heavy":
			return _synth_breath(0.54, 1080.0, 0.76, true)
		&"breath_exhausted":
			return _synth_breath_exhausted()
		&"heartbeat_lub":
			return _synth_heartbeat(0.175, 52.0, 86.0, 0.92, true)
		&"heartbeat_dub":
			return _synth_heartbeat(0.135, 66.0, 108.0, 0.70, false)
		&"ear_ring":
			return _synth_ear_ring()
		&"exert_light":
			return _synth_exert_snap()
		&"exert_heavy":
			return _synth_vocal_formant(0.30, 118.0, 84.0, 520.0, 1180.0, 0.34, 0.30)
		&"pain_light":
			return _synth_vocal_formant(0.27, 152.0, 102.0, 580.0, 1240.0, 0.22, 0.26)
		&"pain_heavy":
			return _synth_vocal_formant(0.48, 168.0, 76.0, 640.0, 1120.0, 0.28, 0.38)
		&"pain_ko":
			return _synth_vocal_formant(0.76, 134.0, 62.0, 480.0, 960.0, 0.36, 0.24)
		&"aggro_threat":
			return _synth_vocal_formant(0.44, 104.0, 82.0, 430.0, 980.0, 0.42, 0.45)
		&"aggro_shove":
			return _synth_vocal_formant(0.34, 146.0, 96.0, 660.0, 1320.0, 0.30, 0.52)
		&"aggro_charge":
			return _synth_vocal_formant(0.42, 138.0, 88.0, 610.0, 1220.0, 0.38, 0.58)
		&"door_open":
			return _synth_door_open()
		&"door_slam":
			return _synth_door_slam()
		&"hallway_hum":
			return _synth_hallway_hum()
		&"parkour_wall_kick":
			return _synth_parkour_wall_kick()
		&"parkour_ledge_grab":
			return _synth_parkour_ledge_grab()
		&"parkour_climb_pull":
			return _synth_parkour_climb_pull()
		&"parkour_land_dry":
			return _synth_parkour_land_dry()
		_:
			return _synth_hit_impact(0.16, 110.0, 45.0, 1000.0, 0.7, 0.2)


static func _build_wav(samples: PackedFloat32Array, loop: bool = false) -> AudioStreamWAV:
	var count: int = samples.size()
	var bytes: PackedByteArray = PackedByteArray()
	bytes.resize(count * 2)
	for i: int in range(count):
		var clamped: float = clampf(tanh(samples[i] * 1.15), -0.99, 0.99)
		var pcm: int = int(round(clamped * 32767.0))
		bytes[i * 2] = pcm & 0xFF
		bytes[i * 2 + 1] = (pcm >> 8) & 0xFF

	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = bytes
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = count
	return wav


static func _make_seamless_loop(samples: PackedFloat32Array, fade_samples: int) -> void:
	var n: int = samples.size()
	var f: int = mini(fade_samples, n / 4)
	for i: int in range(f):
		var t: float = float(i) / float(f)
		var end_idx: int = n - f + i
		samples[end_idx] = lerpf(samples[end_idx], samples[i], t)


static func _synth_rain_loop() -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * 3.6)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 104729

	var b0: float = 0.0
	var b1: float = 0.0
	var b2: float = 0.0
	var lp: float = 0.0
	var drop_env: float = 0.0
	var drop_phase: float = 0.0
	var drop_freq: float = 1800.0

	for i: int in range(n):
		var white: float = rng.randf_range(-1.0, 1.0)
		# Filtro rosa suave para caída constante de lluvia nocturna
		b0 = 0.996 * b0 + white * 0.036
		b1 = 0.960 * b1 + white * 0.095
		b2 = 0.720 * b2 + white * 0.22
		var pink: float = (b0 + b1 + b2 + white * 0.14) * 0.55

		# Hiss de asfalto mojado y micro-gotas sobre persiana metálica
		lp = lp + 0.34 * (pink - lp)
		var high_spray: float = (pink - lp) * 0.65

		if rng.randf() < 0.0042:
			drop_env = rng.randf_range(0.18, 0.45)
			drop_freq = rng.randf_range(1200.0, 3400.0)
			drop_phase = 0.0
		var droplet: float = 0.0
		if drop_env > 0.001:
			drop_phase += TAU * drop_freq / float(SAMPLE_RATE)
			droplet = sin(drop_phase) * drop_env * 0.28
			drop_env *= 0.975

		var swell: float = 0.88 + 0.12 * sin(TAU * float(i) / float(n))
		out[i] = (lp * 0.68 + high_spray + droplet) * swell * 0.75

	_make_seamless_loop(out, int(SAMPLE_RATE * 0.35))
	return _build_wav(out, true)


static func _synth_alley_ambience() -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * 4.2)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 88217

	var brown: float = 0.0
	var wind_lp: float = 0.0
	var wind_bp: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / float(n)
		var w: float = rng.randf_range(-1.0, 1.0)
		# Retumbo grave lejano de la ciudad nocturna (tráfico distante + aire urbano)
		brown = clampf(brown * 0.992 + w * 0.055, -1.0, 1.0)
		# Corriente de viento suave entre las paredes húmedas del callejón
		var wind_mod: float = 0.045 + 0.025 * sin(TAU * t * 1.0)
		wind_lp += wind_mod * (w - wind_lp)
		wind_bp += 0.09 * (wind_lp - wind_bp)
		var draft: float = (wind_lp - wind_bp) * 1.45
		var low_hum: float = sin(TAU * 52.0 * float(i) / float(SAMPLE_RATE)) * 0.06
		out[i] = brown * 0.78 + draft * 0.38 + low_hum

	_make_seamless_loop(out, int(SAMPLE_RATE * 0.45))
	return _build_wav(out, true)


static func _synth_neon_hum() -> AudioStreamWAV:
	# Exactamente 1.6s = 96 ciclos exactos de 60Hz para loop 100% sin saltos
	var n: int = int(SAMPLE_RATE * 1.6)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 60120

	var hp_prev: float = 0.0
	for i: int in range(n):
		var sec: float = float(i) / float(SAMPLE_RATE)
		# Zumbido real de balastro/transformador LED y neón (60Hz + armónicos pares e impares)
		var h1: float = sin(TAU * 60.0 * sec) * 0.14
		var h2: float = sin(TAU * 120.0 * sec) * 0.36
		var h3: float = sin(TAU * 180.0 * sec) * 0.10
		var h4: float = sin(TAU * 240.0 * sec) * 0.16
		var h5: float = sin(TAU * 360.0 * sec) * 0.08
		var w: float = rng.randf_range(-1.0, 1.0)
		var buzz_hiss: float = (w - hp_prev) * 0.045
		hp_prev = w
		var micro_mod: float = 0.92 + 0.08 * sin(TAU * 5.0 * sec)
		out[i] = (h1 + h2 + h3 + h4 + h5 + buzz_hiss) * micro_mod * 0.72

	_make_seamless_loop(out, int(SAMPLE_RATE * 0.08))
	return _build_wav(out, true)


static func _synth_neon_flicker() -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * 0.36)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 44519

	var prev_w: float = 0.0
	for i: int in range(n):
		var u: float = float(i) / float(n)
		var sec: float = float(i) / float(SAMPLE_RATE)
		# Dos ráfagas cortas de chisporroteo eléctrico de neón defectuoso
		var burst_a: float = exp(-pow((u - 0.18) / 0.09, 2.0))
		var burst_b: float = exp(-pow((u - 0.56) / 0.14, 2.0)) * 0.85
		var env: float = maxf(burst_a, burst_b)
		var w: float = rng.randf_range(-1.0, 1.0)
		var spark: float = (w - prev_w) * 0.75
		prev_w = w
		var buzz: float = sin(TAU * 120.0 * sec) * 0.35 + sin(TAU * 240.0 * sec) * 0.25
		var crackle: float = 1.0 if rng.randf() > 0.35 else 0.15
		out[i] = (spark * crackle + buzz) * env * 0.82

	return _build_wav(out, false)


## Chispazo: chasquido seco del arco y, detrás, chispas sueltas que crepitan cada vez más espaciadas.
static func _synth_electric_spark(duration: float, noise_seed: int, snap: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * duration)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = noise_seed

	var prev_w: float = 0.0
	var pop: float = 0.0
	var pop_decay: float = 0.98
	var pop_hz: float = 4000.0
	for i: int in range(n):
		var sec: float = float(i) / float(SAMPLE_RATE)
		var u: float = float(i) / float(n)
		var w: float = rng.randf_range(-1.0, 1.0)
		var bright: float = (w - prev_w) * 0.5
		prev_w = w
		# Unas 130 chispas por segundo al principio, casi ninguna al final
		if rng.randf() < 130.0 * pow(1.0 - u, 2.4) / float(SAMPLE_RATE):
			pop = rng.randf_range(0.25, 0.95) * (1.0 - u * 0.6)
			pop_decay = rng.randf_range(0.955, 0.988)
			pop_hz = rng.randf_range(2600.0, 7200.0)
		pop *= pop_decay
		var crack: float = bright * exp(-sec * 85.0) * 1.7 * snap
		var arc: float = signf(sin(TAU * 120.0 * sec)) * bright * exp(-sec * 13.0) * 0.55
		var fizz: float = bright * pow(1.0 - u, 3.0) * 0.10
		out[i] = crack + arc + fizz + pop * (bright * 0.75 + sin(TAU * pop_hz * sec) * 0.30)

	return _build_wav(out, false)


static func _synth_car_pass_wet() -> AudioStreamWAV:
	var duration: float = 3.2
	var n: int = int(SAMPLE_RATE * duration)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 30911

	var eng_phase: float = 0.0
	var tire_lp: float = 0.0
	var tire_bp: float = 0.0
	for i: int in range(n):
		var u: float = float(i) / float(n)
		# Curva suave de paso (se acerca, pasa frente al callejón al 48% y se aleja)
		var dist_curve: float = exp(-pow((u - 0.48) / 0.24, 2.0))
		var fade_ends: float = smoothstep(0.0, 0.12, u) * smoothstep(1.0, 0.84, u)
		var env: float = dist_curve * fade_ends

		# Efecto Doppler real: frecuencia del motor y llantas baja al cruzar
		var doppler: float = lerpf(1.24, 0.78, smoothstep(0.18, 0.78, u))
		var base_f: float = 68.0 * doppler
		eng_phase += TAU * base_f / float(SAMPLE_RATE)
		var engine: float = sin(eng_phase) * 0.36 + sin(eng_phase * 2.0) * 0.22 + sin(eng_phase * 3.0) * 0.10

		# Ruido característico de neumáticos cortando agua sobre asfalto mojado
		var w: float = rng.randf_range(-1.0, 1.0)
		var cut: float = clampf(0.24 * doppler, 0.10, 0.45)
		tire_lp += cut * (w - tire_lp)
		tire_bp += (cut * 0.35) * (tire_lp - tire_bp)
		var wet_tires: float = (tire_lp - tire_bp) * 1.35 + tire_lp * 0.35

		out[i] = (engine * 0.58 + wet_tires * 0.72) * env * 0.92

	return _build_wav(out, false)


static func _synth_alley_drip() -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * 0.28)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var phase: float = 0.0
	for i: int in range(n):
		var u: float = float(i) / float(n)
		var f: float = lerpf(920.0, 1680.0, clampf(u * 2.4, 0.0, 1.0))
		phase += TAU * f / float(SAMPLE_RATE)
		var env: float = exp(-u * 18.0) * smoothstep(0.0, 0.02, u)
		var echo_u: float = u - 0.36
		var echo: float = exp(-echo_u * 22.0) * 0.25 if echo_u > 0.0 else 0.0
		out[i] = sin(phase) * (env + echo) * 0.75
	return _build_wav(out, false)


static func _synth_footstep_wet() -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * 0.17)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7713
	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(n):
		var u: float = float(i) / float(n)
		var f: float = lerpf(115.0, 48.0, clampf(u * 3.0, 0.0, 1.0))
		phase += TAU * f / float(SAMPLE_RATE)
		var thud: float = sin(phase) * exp(-u * 18.0) * 0.65
		var w: float = rng.randf_range(-1.0, 1.0)
		lp += 0.38 * (w - lp)
		var splash: float = (w - lp) * exp(-maxf(0.0, u - 0.04) * 14.0) * smoothstep(0.0, 0.05, u) * 0.52
		out[i] = (thud + splash) * 0.85
	return _build_wav(out, false)


static func _synth_whoosh(duration: float, f_start: float, f_peak: float, f_end: float, gain: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * duration)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = int(f_peak * 17.0)

	var bp_y1: float = 0.0
	var bp_y2: float = 0.0
	for i: int in range(n):
		var u: float = float(i) / float(n)
		var env: float = sin(u * PI) * pow(1.0 - u * 0.35, 1.2)
		var freq: float = lerpf(f_start, f_peak, smoothstep(0.0, 0.38, u))
		if u > 0.38:
			freq = lerpf(f_peak, f_end, smoothstep(0.38, 1.0, u))
		var alpha: float = clampf(TAU * freq / float(SAMPLE_RATE), 0.03, 0.65)
		var w: float = rng.randf_range(-1.0, 1.0)
		bp_y1 += alpha * (w - bp_y1)
		bp_y2 += (alpha * 0.42) * (bp_y1 - bp_y2)
		out[i] = (bp_y1 - bp_y2) * 1.95 * env * gain

	return _build_wav(out, false)


static func _synth_hit_impact(
	duration: float,
	f_top: float,
	f_bottom: float,
	crack_freq: float,
	gain: float,
	wet_spray: float
) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * duration)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = int(f_top * 31.0 + crack_freq)

	var phase: float = 0.0
	var lp: float = 0.0
	var spray_lp: float = 0.0
	var alpha: float = clampf(TAU * crack_freq / float(SAMPLE_RATE), 0.08, 0.72)

	for i: int in range(n):
		var u: float = float(i) / float(n)
		var sec: float = float(i) / float(SAMPLE_RATE)
		# Golpe grave de masa corporal (caída rápida de pitch tipo cine/boxeo real)
		var body_f: float = lerpf(f_top, f_bottom, 1.0 - exp(-sec * 24.0))
		phase += TAU * body_f / float(SAMPLE_RATE)
		var body: float = sin(phase) * exp(-sec * 13.5) * 0.88

		# Transiente seco de impacto (nudillos / carne / chaqueta)
		var w: float = rng.randf_range(-1.0, 1.0)
		lp += alpha * (w - lp)
		var smack: float = lp * exp(-sec * 36.0) * 0.92
		var transient: float = w * exp(-sec * 95.0) * 0.55

		# Salpicadura sutil de ropa/lluvia al conectar golpe fuerte
		spray_lp += 0.35 * (w - spray_lp)
		var spray: float = (w - spray_lp) * exp(-maxf(0.0, sec - 0.015) * 12.0) * wet_spray * 0.45

		out[i] = (body + smack + transient + spray) * gain * smoothstep(0.0, 0.008, u)

	return _build_wav(out, false)


static func _synth_counter_lock() -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * 0.30)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 91823

	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(n):
		var sec: float = float(i) / float(SAMPLE_RATE)
		var w: float = rng.randf_range(-1.0, 1.0)
		lp += 0.42 * (w - lp)
		# Doble golpe: agarre rápido de muñeca/ropa (0.0s) + chasquido grave de llave (0.055s)
		var grab: float = (w - lp) * exp(-sec * 42.0) * 0.65
		var snap_t: float = maxf(0.0, sec - 0.052)
		var snap_gate: float = 1.0 if sec >= 0.052 else 0.0
		var f: float = lerpf(148.0, 38.0, 1.0 - exp(-snap_t * 20.0))
		phase += TAU * f / float(SAMPLE_RATE)
		var lock_boom: float = sin(phase) * exp(-snap_t * 11.5) * snap_gate * 0.95
		var lock_crack: float = lp * exp(-snap_t * 48.0) * snap_gate * 0.85
		out[i] = (grab + lock_boom + lock_crack) * 0.95

	return _build_wav(out, false)


static func _synth_ko_finisher() -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * 0.56)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 55109

	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(n):
		var sec: float = float(i) / float(SAMPLE_RATE)
		var w: float = rng.randf_range(-1.0, 1.0)
		lp += 0.28 * (w - lp)
		var f: float = lerpf(135.0, 27.0, 1.0 - exp(-sec * 12.0))
		phase += TAU * f / float(SAMPLE_RATE)
		var sub_drop: float = sin(phase) * exp(-sec * 5.8) * 1.0
		var crack: float = (lp * 0.9 + w * 0.45) * exp(-sec * 34.0)
		var reverb_tail: float = lp * exp(-maxf(0.0, sec - 0.05) * 6.5) * 0.34
		out[i] = (sub_drop + crack + reverb_tail) * 0.96

	return _build_wav(out, false)


static func _synth_body_fall_wet() -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * 0.42)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 24801

	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(n):
		var sec: float = float(i) / float(SAMPLE_RATE)
		var w: float = rng.randf_range(-1.0, 1.0)
		lp += 0.32 * (w - lp)
		var f: float = lerpf(88.0, 30.0, 1.0 - exp(-sec * 16.0))
		phase += TAU * f / float(SAMPLE_RATE)
		# Impacto pesado del cuerpo + rebote secundario + salpicadura en charco
		var thud1: float = sin(phase) * exp(-sec * 10.5) * 0.92
		var bounce_t: float = maxf(0.0, sec - 0.13)
		var thud2: float = sin(phase * 1.15) * exp(-bounce_t * 16.0) * (0.42 if sec >= 0.13 else 0.0)
		var puddle: float = (w - lp) * exp(-maxf(0.0, sec - 0.02) * 8.5) * 0.58
		out[i] = (thud1 + thud2 + puddle) * 0.92

	return _build_wav(out, false)


static func _synth_breath(duration: float, center_freq: float, gain: float, tired: bool) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * duration)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 9001 if tired else 9002

	var bp1: float = 0.0
	var bp2: float = 0.0
	var glot_phase: float = 0.0
	for i: int in range(n):
		var u: float = float(i) / float(n)
		# Exhalación humana realista (subida rápida, caída larga y suave)
		var env: float = pow(sin(u * PI), 1.35) * (1.15 - u * 0.45)
		var w: float = rng.randf_range(-1.0, 1.0)
		var f: float = lerpf(center_freq * 1.15, center_freq * 0.72, u)
		var a: float = clampf(TAU * f / float(SAMPLE_RATE), 0.05, 0.55)
		bp1 += a * (w - bp1)
		bp2 += (a * 0.48) * (bp1 - bp2)
		var air: float = (bp1 - bp2) * 2.1

		# Si está agotado, añadir ligero raspado de garganta humana al exhalar
		var throat: float = 0.0
		if tired:
			glot_phase += TAU * lerpf(126.0, 96.0, u) / float(SAMPLE_RATE)
			throat = sin(glot_phase) * 0.14 * smoothstep(0.1, 0.45, u) * smoothstep(1.0, 0.55, u)

		out[i] = (air + throat) * env * gain

	return _build_wav(out, false)


static func _synth_exert_snap() -> AudioStreamWAV:
	# Exhalación seca de boxeador al lanzar jab/directo ("tshh!")
	var n: int = int(SAMPLE_RATE * 0.16)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 13371
	var lp: float = 0.0
	var bp: float = 0.0
	for i: int in range(n):
		var u: float = float(i) / float(n)
		var env: float = smoothstep(0.0, 0.14, u) * exp(-u * 6.8)
		var w: float = rng.randf_range(-1.0, 1.0)
		lp += 0.52 * (w - lp)
		bp += 0.22 * (lp - bp)
		out[i] = (lp - bp) * 2.3 * env * 0.72
	return _build_wav(out, false)


## Sintetizador de tracto vocal humano de 2 formantes (F1/F2) con pulso glótico, jitter orgánico y aspiración.
## Produce quejas, gruñidos de esfuerzo y vocalizaciones agresivas creíbles sin sonar sintético/robótico.
static func _synth_vocal_formant(
	duration: float,
	pitch_start: float,
	pitch_end: float,
	f1_hz: float,
	f2_hz: float,
	breath_mix: float,
	gravel: float
) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * duration)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = int(pitch_start * 100.0 + f1_hz)

	var glot_phase: float = 0.0
	# Dos filtros resonadores de 2º orden (formantes vocales F1 y F2)
	var y1_a: float = 0.0
	var y2_a: float = 0.0
	var y1_b: float = 0.0
	var y2_b: float = 0.0

	var r1: float = 0.90
	var r2: float = 0.87
	var c1: float = 2.0 * r1 * cos(TAU * f1_hz / float(SAMPLE_RATE))
	var c2: float = 2.0 * r2 * cos(TAU * f2_hz / float(SAMPLE_RATE))
	var r1_sq: float = r1 * r1
	var r2_sq: float = r2 * r2

	for i: int in range(n):
		var u: float = float(i) / float(n)
		var env: float = smoothstep(0.0, 0.12, u) * pow(maxf(0.0, 1.0 - u), 0.72)

		# Curva de tono humana + micro-jitter áspero (voz rasposa de esfuerzo/dolor/agresión)
		var pitch: float = lerpf(pitch_start, pitch_end, smoothstep(0.0, 0.92, u))
		var jitter: float = 1.0 + sin(u * TAU * 19.0) * (0.025 * gravel) + rng.randf_range(-0.012, 0.012) * gravel
		glot_phase = fposmod(glot_phase + (pitch * jitter) / float(SAMPLE_RATE), 1.0)

		# Onda glótica asimétrica (rica en armónicos naturales, mucho más humana que una senoidal)
		var glottal: float = sin(glot_phase * TAU) + 0.55 * sin(glot_phase * TAU * 2.0) + 0.28 * sin(glot_phase * TAU * 3.0)
		if gravel > 0.15:
			glottal += 0.22 * gravel * sin(glot_phase * PI) # Sub-armónico rasposo (growl)

		var breath: float = rng.randf_range(-1.0, 1.0) * breath_mix
		var exc: float = (glottal * 0.42 + breath) * env

		# Paso por formantes F1 (garganta/boca abierta) y F2 (timbre vocal)
		var out_a: float = exc * 0.14 + c1 * y1_a - r1_sq * y2_a
		y2_a = y1_a
		y1_a = out_a

		var out_b: float = exc * 0.10 + c2 * y1_b - r2_sq * y2_b
		y2_b = y1_b
		y1_b = out_b

		out[i] = (out_a * 0.75 + out_b * 0.45 + breath * env * 0.28) * 1.15

	return _build_wav(out, false)


static func _synth_door_open() -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * 0.36)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 66401
	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(n):
		var u: float = float(i) / float(n)
		var w: float = rng.randf_range(-1.0, 1.0)
		lp += 0.35 * (w - lp)
		# Clic metálico de pestillo + crujido breve de bisagra vieja
		var latch: float = lp * exp(-u * 38.0) * 0.75
		var creak_f: float = lerpf(260.0, 420.0, u) + sin(u * TAU * 7.0) * 32.0
		phase += TAU * creak_f / float(SAMPLE_RATE)
		var creak: float = (sin(phase) * 0.4 + sin(phase * 2.1) * 0.25) * smoothstep(0.08, 0.28, u) * exp(-maxf(0.0, u - 0.25) * 5.0) * 0.42
		out[i] = (latch + creak) * 0.85
	return _build_wav(out, false)


static func _synth_door_slam() -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * 0.46)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 77809
	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(n):
		var sec: float = float(i) / float(SAMPLE_RATE)
		var w: float = rng.randf_range(-1.0, 1.0)
		lp += 0.28 * (w - lp)
		# Golpe seco y hueco de madera contra marco + eco de pasillo cerrado
		var f: float = lerpf(130.0, 36.0, 1.0 - exp(-sec * 16.0))
		phase += TAU * f / float(SAMPLE_RATE)
		var bang: float = sin(phase) * exp(-sec * 9.0) * 0.98
		var wood_crack: float = (lp * 0.95 + w * 0.55) * exp(-sec * 28.0)
		var rattle_t: float = maxf(0.0, sec - 0.09)
		var rattle: float = lp * exp(-rattle_t * 14.0) * (0.35 if sec >= 0.09 else 0.0)
		out[i] = (bang + wood_crack + rattle) * 0.98
	return _build_wav(out, false)


static func _synth_hallway_hum() -> AudioStreamWAV:
	# Zumbido interior opresivo de pasillo de edificio viejo (fluorescentes + tuberías + ciudad amortiguada)
	var n: int = int(SAMPLE_RATE * 2.4)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 50502
	var brown: float = 0.0
	for i: int in range(n):
		var sec: float = float(i) / float(SAMPLE_RATE)
		var w: float = rng.randf_range(-1.0, 1.0)
		brown = clampf(brown * 0.994 + w * 0.042, -1.0, 1.0)
		var fluor: float = sin(TAU * 60.0 * sec) * 0.12 + sin(TAU * 120.0 * sec) * 0.20 + sin(TAU * 240.0 * sec) * 0.07
		out[i] = (brown * 0.62 + fluor * 0.45) * 0.72
	_make_seamless_loop(out, int(SAMPLE_RATE * 0.16))
	return _build_wav(out, true)


## Latido cardíaco acústico orgánico realista (fonocardiograma S1 "LUB" / S2 "DUB"):
## Sin barridos electrónicos ni clipping: filtro pasa-bajos de 3 polos sobre pulso sanguíneo + resonancia torácica suave.
static func _synth_heartbeat(
	duration: float,
	body_hz: float,
	valve_hz: float,
	gain: float,
	is_s1: bool
) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * duration)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 71021 if is_s1 else 71089

	# Coeficientes de filtro pasa-bajos 3-polos (cálido y amortiguado como pecho humano) + filtro DC (~28 Hz)
	var lp_cutoff: float = 92.0 if is_s1 else 118.0
	var alpha_lp: float = clampf((TAU * lp_cutoff) / (TAU * lp_cutoff + float(SAMPLE_RATE)), 0.005, 0.25)
	var alpha_hp: float = clampf((TAU * 28.0) / (TAU * 28.0 + float(SAMPLE_RATE)), 0.001, 0.10)

	var lp1: float = 0.0
	var lp2: float = 0.0
	var lp3: float = 0.0
	var hp_state: float = 0.0
	var out_lp1: float = 0.0
	var out_lp2: float = 0.0
	var alpha_smooth: float = clampf((TAU * (125.0 if is_s1 else 155.0)) / (TAU * (125.0 if is_s1 else 155.0) + float(SAMPLE_RATE)), 0.01, 0.35)

	var peak_u: float = 0.24 if is_s1 else 0.21
	var width_rise: float = 0.12 if is_s1 else 0.10
	var width_fall: float = 0.26 if is_s1 else 0.23
	var valve_peak_u: float = 0.19 if is_s1 else 0.17
	var max_abs: float = 0.0001

	for i: int in range(n):
		var sec: float = float(i) / float(SAMPLE_RATE)
		var u: float = float(i) / float(max(1, n - 1))

		# Envolvente gaussiana asimétrica suave (cero clics ni ataques sintéticos)
		var du: float = u - peak_u
		var sigma: float = width_rise if du < 0.0 else width_fall
		var body_env: float = exp(-0.5 * (du / sigma) * (du / sigma))
		var fade_ends: float = smoothstep(0.0, 0.06, u) * smoothstep(1.0, 0.84, u)
		body_env *= fade_ends

		# Pulso orgánico de cierre valvular (más breve y amortiguado)
		var dv: float = u - valve_peak_u
		var valve_env: float = exp(-0.5 * (dv / 0.095) * (dv / 0.095)) * fade_ends

		# Ruido sanguíneo/tisular fuertemente filtrado en 3 polos (sonido sordo real del músculo cardíaco)
		var w: float = rng.randf_range(-1.0, 1.0)
		lp1 += alpha_lp * (w - lp1)
		lp2 += alpha_lp * (lp1 - lp2)
		lp3 += alpha_lp * (lp2 - lp3)
		var blood_thud: float = lp3 * 9.5 * body_env

		# Modulación orgánica sutil para que jamás suene como onda senoidal pura
		var organic_mod: float = 1.0 + clampf(lp2 * 2.2, -0.22, 0.22)
		var chest_body: float = sin(TAU * body_hz * sec + 0.35) * body_env * 0.42 * organic_mod
		var valve_body: float = sin(TAU * valve_hz * sec + 1.10) * valve_env * (0.24 if is_s1 else 0.30) * organic_mod

		# En S1, un leve segundo eco muscular ~28ms después reproduce el "L-U-B" real del ventrículo
		var s1_echo: float = 0.0
		if is_s1:
			var de: float = u - 0.44
			var echo_env: float = exp(-0.5 * (de / 0.14) * (de / 0.14)) * fade_ends
			s1_echo = (sin(TAU * (body_hz * 0.86) * sec) * 0.16 + lp3 * 3.8) * echo_env

		var raw: float = blood_thud + chest_body + valve_body + s1_echo

		# Filtro pasa-bajos final de 2 polos + bloqueo sub-28Hz para calidez natural tipo cine/estetoscopio
		out_lp1 += alpha_smooth * (raw - out_lp1)
		out_lp2 += alpha_smooth * (out_lp1 - out_lp2)
		hp_state += alpha_hp * (out_lp2 - hp_state)
		var clean: float = out_lp2 - hp_state

		out[i] = clean
		max_abs = maxf(max_abs, absf(clean))

	# Normalización limpia dentro del rango lineal (< 0.72 para evitar distorsión/saturación de tanh)
	var target_peak: float = clampf(0.68 * gain, 0.15, 0.74)
	var norm: float = target_peak / max_abs
	for i: int in range(n):
		out[i] *= norm
	return _build_wav(out, false)


## Jadeo agotado y quebrado en 2 fases (inhalación desesperada + exhalación áspera temblorosa por cansancio/dolor).
static func _synth_breath_exhausted() -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * 0.96)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 44291
	var lp1: float = 0.0
	var hp1: float = 0.0
	var glot_phase: float = 0.0
	for i: int in range(n):
		var u: float = float(i) / float(max(1, n - 1))
		var w: float = rng.randf_range(-1.0, 1.0)
		lp1 += 0.24 * (w - lp1)
		hp1 += 0.07 * (lp1 - hp1)
		var air_band: float = (lp1 - hp1) * 2.4

		# Fase 1 (0.0 -> 0.40): inhalación corta y rasposa
		var inhale_env: float = 0.0
		if u < 0.42:
			var iu: float = u / 0.42
			inhale_env = sin(iu * PI) * (0.72 + 0.18 * sin(iu * TAU * 4.5))
		# Fase 2 (0.44 -> 1.0): exhalación pesada y temblorosa con leve quejido de garganta
		var exhale_env: float = 0.0
		if u >= 0.44:
			var eu: float = (u - 0.44) / 0.56
			exhale_env = smoothstep(0.0, 0.16, eu) * pow(maxf(0.0, 1.0 - eu), 0.78) * (0.95 + 0.14 * sin(eu * TAU * 6.0))

		var vocal_f: float = lerpf(132.0, 88.0, u)
		glot_phase = fposmod(glot_phase + vocal_f / float(SAMPLE_RATE), 1.0)
		var rasp: float = (sin(glot_phase * TAU) * 0.55 + sin(glot_phase * TAU * 2.0) * 0.28) * exhale_env * 0.24
		out[i] = (air_band * (inhale_env * 0.62 + exhale_env * 0.88) + rasp) * 0.92
	return _build_wav(out, false)


## Pitido agudo cinematográfico breve de conmoción al recibir un impacto severo estando herido.
static func _synth_ear_ring() -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * 1.45)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	for i: int in range(n):
		var sec: float = float(i) / float(SAMPLE_RATE)
		var u: float = float(i) / float(max(1, n - 1))
		var env: float = smoothstep(0.0, 0.03, u) * exp(-sec * 2.15)
		var ring: float = sin(TAU * 3120.0 * sec) * 0.16 + sin(TAU * 4680.0 * sec) * 0.05
		out[i] = ring * env
	return _build_wav(out, false)


## Patada seca de suela contra muro/ladrillo al impulsarse en escalada de parkour (sin chapoteo ni sonido de golpe).
static func _synth_parkour_wall_kick() -> AudioStreamWAV:
	var dur: float = 0.14
	var n: int = int(SAMPLE_RATE * dur)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 91827
	var lp: float = 0.0
	var hp: float = 0.0
	var phase: float = 0.0
	for i: int in range(n):
		var sec: float = float(i) / float(SAMPLE_RATE)
		var u: float = float(i) / float(max(1, n - 1))
		var freq: float = lerpf(126.0, 48.0, minf(1.0, sec / 0.055))
		phase += TAU * freq / float(SAMPLE_RATE)
		var thump: float = sin(phase) * exp(-sec * 36.0) * 0.56
		var w: float = rng.randf_range(-1.0, 1.0)
		lp += 0.34 * (w - lp)
		hp += 0.12 * (lp - hp)
		var grit: float = (lp - hp) * exp(-sec * 24.0) * smoothstep(0.0, 0.08, u) * 0.52
		out[i] = (thump + grit) * 0.78
	return _build_wav(out, false)


## Agarre rápido a dos manos sobre cornisa/borde de hormigón (doble toque sordo de palmas + roce seco de agarre).
static func _synth_parkour_ledge_grab() -> AudioStreamWAV:
	var dur: float = 0.17
	var n: int = int(SAMPLE_RATE * dur)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 77319
	var lp: float = 0.0
	var hp: float = 0.0
	var lp_s: float = 0.0
	for i: int in range(n):
		var sec: float = float(i) / float(SAMPLE_RATE)
		var w: float = rng.randf_range(-1.0, 1.0)
		lp += 0.26 * (w - lp)
		hp += 0.07 * (lp - hp)
		var band: float = lp - hp
		lp_s += 0.14 * (w - lp_s)
		# Mano 1 en t=0.000s, Mano 2 en t=0.022s (doble palmada seca natural sobre borde)
		var env1: float = smoothstep(0.0, 0.005, sec) * exp(-sec * 42.0)
		var sec2: float = maxf(0.0, sec - 0.022)
		var env2: float = (smoothstep(0.0, 0.005, sec2) * exp(-sec2 * 38.0)) if sec >= 0.022 else 0.0
		var palm_body: float = (sin(TAU * 98.0 * sec) * env1 + sin(TAU * 86.0 * sec2) * env2 * 0.85) * 0.34
		var palm_slap: float = band * (env1 * 0.72 + env2 * 0.62)
		var grip_scuff: float = lp_s * smoothstep(0.015, 0.055, sec) * exp(-maxf(0.0, sec - 0.03) * 16.0) * 0.36
		out[i] = (palm_body + palm_slap + grip_scuff) * 0.76
	return _build_wav(out, false)


## Roce sutil de chaqueta y fricción seca al trepar y subir el pecho sobre el borde de una pared/plataforma.
static func _synth_parkour_climb_pull() -> AudioStreamWAV:
	var dur: float = 0.26
	var n: int = int(SAMPLE_RATE * dur)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 61543
	var lp1: float = 0.0
	var hp1: float = 0.0
	for i: int in range(n):
		var u: float = float(i) / float(max(1, n - 1))
		var w: float = rng.randf_range(-1.0, 1.0)
		lp1 += 0.22 * (w - lp1)
		hp1 += 0.08 * (lp1 - hp1)
		var cloth: float = (lp1 - hp1) * 1.35
		var env: float = sin(u * PI) * (0.78 + 0.22 * sin(u * TAU * 3.0))
		out[i] = cloth * env * 0.42
	return _build_wav(out, false)


## Aterrizaje seco y firme con zapatillas/botas sobre plataforma o muro (sin chapoteo de agua).
static func _synth_parkour_land_dry() -> AudioStreamWAV:
	var dur: float = 0.18
	var n: int = int(SAMPLE_RATE * dur)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 33917
	var lp: float = 0.0
	var hp: float = 0.0
	var ph: float = 0.0
	for i: int in range(n):
		var sec: float = float(i) / float(SAMPLE_RATE)
		var freq: float = lerpf(96.0, 42.0, minf(1.0, sec / 0.07))
		ph += TAU * freq / float(SAMPLE_RATE)
		var thud: float = sin(ph) * exp(-sec * 28.0) * 0.58
		var sec2: float = maxf(0.0, sec - 0.032)
		var heel2: float = (sin(TAU * 72.0 * sec2) * exp(-sec2 * 34.0) * 0.34) if sec >= 0.032 else 0.0
		var w: float = rng.randf_range(-1.0, 1.0)
		lp += 0.28 * (w - lp)
		hp += 0.09 * (lp - hp)
		var scuff: float = (lp - hp) * exp(-sec * 22.0) * 0.46
		out[i] = (thud + heel2 + scuff) * 0.78
	return _build_wav(out, false)
