extends Node
## Autoload global de Audio Data-Driven y UGC-Ready (`SoundManager`).
## - Carga archivos reales (.wav / .ogg / .mp3) configurados en `res://data/audio/sound_bank.json`.
## - Soporta bancos multi-variación (`"files": [...]`) para que cada golpe, esquive, pisada, queja y gruñido
##   reproduzca distintas tomas reales sin repetición mecánica.
## - Si un sonido no tiene archivo en disco, usa `ProceduralSoundSynth` como respaldo automático.

const SOUND_BANK_PATH: String = "res://data/audio/sound_bank.json"
const POOL_2D_SIZE: int = 12
const POOL_3D_SIZE: int = 22
const POOL_2D_SIZE_WEB: int = 8
const POOL_3D_SIZE_WEB: int = 12

var _sound_meta: Dictionary = {}
## sound_id -> Array[AudioStream]
var _stream_variants: Dictionary = {}
var _last_variant_idx: Dictionary = {}
var _last_play_msec: Dictionary = {}

var _pool_2d: Array[AudioStreamPlayer] = []
var _pool_3d: Array[AudioStreamPlayer3D] = []
var _breath_player: AudioStreamPlayer = null
var _breath_id: StringName = &""
var _breath_goal: float = 0.0
var _breath_level: float = 0.0
var _breath_mouth_busy: bool = false
var _breath_fed_msec: int = -10000
var _heartbeat_player: AudioStreamPlayer = null
var _audio_3d_root: Node3D = null

## Capas de atmósfera (Callejón lluvioso / Pasillo Daredevil)
var _alley_active: bool = false
var _rain_player: AudioStreamPlayer = null
var _alley_amb_player: AudioStreamPlayer = null
var _neon_hum_player: AudioStreamPlayer3D = null
var _car_player: AudioStreamPlayer3D = null

var _neon_world_pos: Vector3 = Vector3(-4.46, 3.92, 1.6)
var _street_world_pos: Vector3 = Vector3(0.0, 1.4, -18.5)
var _car_timer: float = 4.5
var _car_moving: bool = false
var _car_elapsed: float = 0.0
var _car_duration: float = 4.2
var _car_start_pos: Vector3 = Vector3.ZERO
var _car_end_pos: Vector3 = Vector3.ZERO
var _drip_timer: float = 2.8
var _rain_base_db: float = -11.0
var _amb_base_db: float = -15.5
var _wounded_duck_weight: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_add_master_limiter()
	_load_sound_bank()
	_build_pools()
	_prewarm_core_streams()


## En plena pelea se suman tantos golpes, voces y latidos que la mezcla saturaba y crujía.
func _add_master_limiter() -> void:
	var limiter: AudioEffectHardLimiter = AudioEffectHardLimiter.new()
	limiter.pre_gain_db = -2.0
	limiter.ceiling_db = -1.0
	limiter.release = 0.12
	AudioServer.add_bus_effect(0, limiter)


func _process(delta: float) -> void:
	_update_player_breath(delta)
	if not _alley_active or get_tree().paused:
		return

	# 1. Tráfico real pasando por la calle al fondo del callejón con paneo 3D espacial
	if _car_moving and _car_player != null:
		_car_elapsed += delta
		var t: float = clampf(_car_elapsed / maxf(0.2, _car_duration), 0.0, 1.0)
		_car_player.global_position = _car_start_pos.lerp(_car_end_pos, t)
		if t >= 1.0:
			_car_moving = false
			if _car_player.playing:
				_car_player.stop()
			_car_timer = randf_range(8.5, 16.5)
	else:
		_car_timer -= delta
		if _car_timer <= 0.0:
			_spawn_passing_car()

	# 2. Goteo ocasional de agua en tuberías y charcos
	_drip_timer -= delta
	if _drip_timer <= 0.0:
		_drip_timer = randf_range(2.6, 6.2)
		var drip_pos: Vector3 = Vector3(
			randf_range(-4.2, 4.2),
			randf_range(0.2, 2.2),
			randf_range(-10.0, 6.0)
		)
		play_sfx_3d(&"alley_drip", drip_pos, randf_range(-3.0, 1.5))


## Inicia la atmósfera nocturna completa del callejón: lluvia real, calle/tráfico, neón 3D y autos pasando.
func start_alley_ambience(neon_pos: Vector3, street_pos: Vector3 = Vector3(0.0, 1.4, -18.5)) -> void:
	stop_alley_ambience()
	_neon_world_pos = neon_pos
	_street_world_pos = street_pos
	_alley_active = true
	_car_moving = false
	_car_timer = randf_range(3.5, 7.0)
	_drip_timer = randf_range(1.8, 3.8)

	if _rain_player != null:
		_rain_player.stream = _pick_stream(&"rain_loop")
		_rain_base_db = _get_meta_float(&"rain_loop", "volume_db", -11.0)
		_rain_player.volume_db = _rain_base_db
		_rain_player.play()

	if _alley_amb_player != null:
		_alley_amb_player.stream = _pick_stream(&"alley_ambience")
		_amb_base_db = _get_meta_float(&"alley_ambience", "volume_db", -15.5)
		_alley_amb_player.volume_db = _amb_base_db
		_alley_amb_player.play()

	if _neon_hum_player != null:
		_neon_hum_player.stream = _pick_stream(&"neon_hum")
		_neon_hum_player.volume_db = _get_meta_float(&"neon_hum", "volume_db", -10.5)
		_neon_hum_player.max_distance = _get_meta_float(&"neon_hum", "max_distance", 13.5)
		_neon_hum_player.global_position = _neon_world_pos
		_neon_hum_player.play()


## Inicia la atmósfera interior opresiva de pasillo (zumbido fluorescente, ciudad amortiguada y lluvia lejana).
func start_hallway_ambience(lamp_pos: Vector3 = Vector3(0.0, 2.85, -4.0)) -> void:
	stop_alley_ambience()
	_neon_world_pos = lamp_pos
	_alley_active = true
	_car_moving = false
	_car_timer = randf_range(10.0, 19.0)
	_drip_timer = randf_range(4.5, 9.0)
	_street_world_pos = Vector3(0.0, 1.0, -26.0)

	if _alley_amb_player != null:
		_alley_amb_player.stream = _pick_stream(&"hallway_hum")
		_amb_base_db = _get_meta_float(&"hallway_hum", "volume_db", -14.0)
		_alley_amb_player.volume_db = _amb_base_db
		_alley_amb_player.play()

	if _rain_player != null:
		_rain_player.stream = _pick_stream(&"rain_loop")
		_rain_base_db = _get_meta_float(&"rain_loop", "volume_db", -11.0) - 12.5
		_rain_player.volume_db = _rain_base_db
		_rain_player.play()

	if _neon_hum_player != null:
		_neon_hum_player.stream = _pick_stream(&"neon_hum")
		_neon_hum_player.volume_db = _get_meta_float(&"neon_hum", "volume_db", -10.5) - 2.0
		_neon_hum_player.max_distance = 14.0
		_neon_hum_player.global_position = _neon_world_pos
		_neon_hum_player.play()


func stop_alley_ambience() -> void:
	_alley_active = false
	_car_moving = false
	if _rain_player != null and _rain_player.playing:
		_rain_player.stop()
	if _alley_amb_player != null and _alley_amb_player.playing:
		_alley_amb_player.stop()
	if _neon_hum_player != null and _neon_hum_player.playing:
		_neon_hum_player.stop()
	if _car_player != null and _car_player.playing:
		_car_player.stop()
	if _heartbeat_player != null and _heartbeat_player.playing:
		_heartbeat_player.stop()
	stop_breath(0.0)


func trigger_neon_flicker_buzz(world_pos: Vector3) -> void:
	if not _alley_active:
		return
	play_sfx_3d(&"neon_flicker", world_pos, 0.0, 1.0, 320)


## Atenúa progresivamente el ambiente (lluvia/pasillo) cuando el protagonista está gravemente herido
## para que los latidos del corazón y la respiración agitada tomen protagonismo total.
func set_wounded_audio_intensity(severity: float) -> void:
	_wounded_duck_weight = clampf(severity, 0.0, 1.0)
	if not _alley_active:
		return
	var duck_db: float = -13.0 * _wounded_duck_weight
	if _rain_player != null:
		_rain_player.volume_db = _rain_base_db + duck_db
	if _alley_amb_player != null:
		_alley_amb_player.volume_db = _amb_base_db + duck_db


## Canal dedicado para latidos cardíacos del protagonista (nunca compite ni se corta con otros SFX 2D).
func play_heartbeat(sound_id: StringName, volume_offset_db: float = 0.0, pitch_scale_mult: float = 1.0) -> void:
	if _heartbeat_player == null:
		return
	var stream: AudioStream = _pick_stream(sound_id)
	if stream == null:
		return
	_heartbeat_player.stream = stream
	_heartbeat_player.volume_db = _get_meta_float(sound_id, "volume_db", 2.5) + volume_offset_db
	var pmin: float = _get_meta_float(sound_id, "pitch_min", 0.98)
	var pmax: float = _get_meta_float(sound_id, "pitch_max", 1.02)
	_heartbeat_player.pitch_scale = clampf(randf_range(pmin, pmax) * pitch_scale_mult, 0.80, 1.25)
	_heartbeat_player.play()


## Respiración del protagonista. Se llama en cada tick con el esfuerzo (0 = no se oye, 1 = sin aliento).
func set_player_breath(effort: float, mouth_busy: bool) -> void:
	_breath_goal = clampf(effort, 0.0, 1.0)
	_breath_mouth_busy = mouth_busy
	_breath_fed_msec = Time.get_ticks_msec()


func stop_breath(_fade_sec: float = 0.25) -> void:
	_breath_goal = 0.0
	_breath_level = 0.0


func _update_player_breath(delta: float) -> void:
	if _breath_player == null:
		return
	# Si nadie la alimenta (menú, cambio de escena) se apaga sola
	if Time.get_ticks_msec() - _breath_fed_msec > 400:
		_breath_goal = 0.0
	_breath_level = move_toward(_breath_level, _breath_goal, delta * (0.9 if _breath_goal > _breath_level else 0.22))
	# Jadeo rápido cuando está agotado, respiración honda al recuperarse; solo cambia con la boca en silencio
	var want: StringName = _breath_id
	if _breath_level > 0.60:
		want = &"breath_exhausted"
	elif _breath_level < 0.46 or _breath_id == &"":
		want = &"breath_heavy"
	var target_db: float = -46.0
	if _breath_level > 0.03 and not _breath_mouth_busy and want == _breath_id:
		target_db = get_volume_db(_breath_id) + lerpf(-13.0, 2.0, _breath_level)
	_breath_player.volume_db = move_toward(_breath_player.volume_db, target_db, delta * 320.0)
	if _breath_player.volume_db > -45.0:
		_breath_player.pitch_scale = lerpf(0.96, 1.04, _breath_level)
		return
	if want != _breath_id or (_breath_level > 0.03 and not _breath_player.playing):
		_breath_id = want
		_breath_player.stream = _pick_stream(want)
		_breath_player.play(randf() * _breath_player.stream.get_length() * 0.8)
	elif _breath_level <= 0.03 and _breath_player.playing:
		_breath_player.stop()



## Reproduce un efecto 2D (impactos globales o latidos del protagonista).
func play_sfx(
	sound_id: StringName,
	volume_offset_db: float = 0.0,
	pitch_scale_mult: float = 1.0,
	cooldown_ms: int = 45
) -> void:
	if not _can_play_now(String(sound_id), cooldown_ms):
		return
	var stream: AudioStream = _pick_stream(sound_id)
	if stream == null:
		return
	var player: AudioStreamPlayer = _acquire_2d_player()
	if player == null:
		return
	player.stream = stream
	player.volume_db = _get_meta_float(sound_id, "volume_db", -5.0) + volume_offset_db
	var pmin: float = _get_meta_float(sound_id, "pitch_min", 0.94)
	var pmax: float = _get_meta_float(sound_id, "pitch_max", 1.06)
	player.pitch_scale = clampf(randf_range(pmin, pmax) * pitch_scale_mult, 0.55, 1.85)
	player.play()


## Reproduce un efecto espacial 3D en el mundo (golpes, esquives, puertas, pisadas, quejas, agresividad).
func play_sfx_3d(
	sound_id: StringName,
	world_pos: Vector3,
	volume_offset_db: float = 0.0,
	pitch_scale_mult: float = 1.0,
	cooldown_ms: int = 45
) -> void:
	if not _can_play_now(String(sound_id), cooldown_ms):
		return
	var stream: AudioStream = _pick_stream(sound_id)
	if stream == null:
		return
	var player: AudioStreamPlayer3D = _acquire_3d_player()
	if player == null:
		return
	player.stream = stream
	player.global_position = world_pos
	player.volume_db = _get_meta_float(sound_id, "volume_db", -4.0) + volume_offset_db
	player.max_distance = _get_meta_float(sound_id, "max_distance", 18.0)
	player.unit_size = 4.6
	var pmin: float = _get_meta_float(sound_id, "pitch_min", 0.92)
	var pmax: float = _get_meta_float(sound_id, "pitch_max", 1.08)
	player.pitch_scale = clampf(randf_range(pmin, pmax) * pitch_scale_mult, 0.55, 1.85)
	player.play()


func _spawn_passing_car() -> void:
	if _car_player == null:
		return
	var stream: AudioStream = _pick_stream(&"car_pass_wet")
	if stream == null:
		return
	var from_left: bool = randf() < 0.5
	var span_x: float = 24.0
	var z_pos: float = _street_world_pos.z + randf_range(-3.0, 2.0)
	_car_start_pos = Vector3(-span_x if from_left else span_x, _street_world_pos.y, z_pos)
	_car_end_pos = Vector3(span_x if from_left else -span_x, _street_world_pos.y, z_pos)
	_car_elapsed = 0.0
	var pitch_s: float = randf_range(0.86, 1.14)
	_car_duration = 4.2 / pitch_s
	_car_moving = true

	_car_player.stream = stream
	_car_player.global_position = _car_start_pos
	_car_player.volume_db = _get_meta_float(&"car_pass_wet", "volume_db", -9.0) + randf_range(-3.0, 2.0)
	_car_player.max_distance = _get_meta_float(&"car_pass_wet", "max_distance", 38.0)
	_car_player.unit_size = 8.0
	_car_player.pitch_scale = pitch_s
	_car_player.play()


func _load_sound_bank() -> void:
	_sound_meta.clear()
	if not FileAccess.file_exists(SOUND_BANK_PATH):
		return
	var f: FileAccess = FileAccess.open(SOUND_BANK_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		var root_d: Dictionary = parsed as Dictionary
		var sounds_v: Variant = root_d.get("sounds", {})
		if sounds_v is Dictionary:
			_sound_meta = sounds_v as Dictionary


func _build_pools() -> void:
	_audio_3d_root = Node3D.new()
	_audio_3d_root.name = "Audio3DRoot"
	add_child(_audio_3d_root)

	_rain_player = AudioStreamPlayer.new()
	_rain_player.name = "RainLoopPlayer"
	_rain_player.finished.connect(func() -> void:
		if _alley_active and _rain_player != null and _rain_player.stream != null:
			_rain_player.play()
	)
	add_child(_rain_player)

	_alley_amb_player = AudioStreamPlayer.new()
	_alley_amb_player.name = "AlleyAmbiencePlayer"
	_alley_amb_player.finished.connect(func() -> void:
		if _alley_active and _alley_amb_player != null and _alley_amb_player.stream != null:
			_alley_amb_player.play()
	)
	add_child(_alley_amb_player)

	_neon_hum_player = AudioStreamPlayer3D.new()
	_neon_hum_player.name = "NeonHumPlayer3D"
	_neon_hum_player.unit_size = 3.5
	_neon_hum_player.attenuation_filter_cutoff_hz = 4800.0
	_neon_hum_player.finished.connect(func() -> void:
		if _alley_active and _neon_hum_player != null and _neon_hum_player.stream != null:
			_neon_hum_player.play()
	)
	_audio_3d_root.add_child(_neon_hum_player)

	_car_player = AudioStreamPlayer3D.new()
	_car_player.name = "PassingCarPlayer3D"
	_car_player.unit_size = 8.0
	_car_player.attenuation_filter_cutoff_hz = 3600.0
	_audio_3d_root.add_child(_car_player)

	_breath_player = AudioStreamPlayer.new()
	_breath_player.name = "ProtagonistBreathPlayer"
	add_child(_breath_player)

	_heartbeat_player = AudioStreamPlayer.new()
	_heartbeat_player.name = "ProtagonistHeartbeatPlayer"
	add_child(_heartbeat_player)

	var is_web: bool = OS.has_feature("web")
	var pool_2d_cnt: int = POOL_2D_SIZE_WEB if is_web else POOL_2D_SIZE
	var pool_3d_cnt: int = POOL_3D_SIZE_WEB if is_web else POOL_3D_SIZE

	for i: int in range(pool_2d_cnt):
		var p2: AudioStreamPlayer = AudioStreamPlayer.new()
		p2.name = "SFX2D_%d" % i
		add_child(p2)
		_pool_2d.append(p2)

	for j: int in range(pool_3d_cnt):
		var p3: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
		p3.name = "SFX3D_%d" % j
		p3.attenuation_filter_cutoff_hz = 20500.0 if is_web else 6800.0
		_audio_3d_root.add_child(p3)
		_pool_3d.append(p3)


func _prewarm_core_streams() -> void:
	for k_var: Variant in _sound_meta.keys():
		var sid: StringName = StringName(str(k_var))
		_ensure_variants_loaded(sid)
	for extra_sid: StringName in [&"heartbeat_lub", &"heartbeat_dub", &"ear_ring"]:
		_ensure_variants_loaded(extra_sid)


## Acceso al banco para nodos con canales propios (p. ej. el público de la jaula).
func get_stream(sound_id: StringName) -> AudioStream:
	return _pick_stream(sound_id)


func get_volume_db(sound_id: StringName) -> float:
	return _get_meta_float(sound_id, "volume_db", -5.0)


func _pick_stream(sound_id: StringName) -> AudioStream:
	var list: Array[AudioStream] = _ensure_variants_loaded(sound_id)
	if list.is_empty():
		return null
	if list.size() == 1:
		return list[0]
	var prev_idx: int = int(_last_variant_idx.get(sound_id, -1))
	var idx: int = randi() % list.size()
	if idx == prev_idx:
		idx = (idx + 1 + (randi() % (list.size() - 1))) % list.size()
	_last_variant_idx[sound_id] = idx
	return list[idx]


func _ensure_variants_loaded(sound_id: StringName) -> Array[AudioStream]:
	if _stream_variants.has(sound_id):
		return _stream_variants[sound_id] as Array[AudioStream]

	var loaded_list: Array[AudioStream] = []
	var key: String = String(sound_id)
	var should_loop: bool = false

	if _sound_meta.has(key):
		var entry: Dictionary = _sound_meta[key] as Dictionary
		should_loop = bool(entry.get("loop", false))

		# 1. Cargar array de múltiples tomas reales (`"files": [...]`)
		var files_v: Variant = entry.get("files", [])
		if files_v is Array:
			for path_v: Variant in (files_v as Array):
				var fp: String = str(path_v)
				var s: AudioStream = _load_audio_file(fp, should_loop)
				if s != null:
					loaded_list.append(s)

		# 2. Compatibilidad con entrada única (`"file": "..."`)
		var single_fp: String = str(entry.get("file", ""))
		if not single_fp.is_empty():
			var s_one: AudioStream = _load_audio_file(single_fp, should_loop)
			if s_one != null:
				loaded_list.append(s_one)

	# Respaldo automático sintetizado si no hubiera archivo real
	if loaded_list.is_empty():
		loaded_list.append(ProceduralSoundSynth.synthesize(sound_id))

	_stream_variants[sound_id] = loaded_list
	return loaded_list


func _load_audio_file(file_path: String, should_loop: bool) -> AudioStream:
	if file_path.is_empty() or not ResourceLoader.exists(file_path):
		return null
	var res: Resource = load(file_path)
	if not (res is AudioStream):
		return null
	var stream: AudioStream = res as AudioStream
	if should_loop:
		if stream is AudioStreamOggVorbis:
			(stream as AudioStreamOggVorbis).loop = true
		elif stream is AudioStreamMP3:
			(stream as AudioStreamMP3).loop = true
		elif stream is AudioStreamWAV:
			var wav: AudioStreamWAV = stream as AudioStreamWAV
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_begin = 0
			wav.loop_end = int(round(wav.get_length() * float(wav.mix_rate)))
	return stream


func _get_meta_float(sound_id: StringName, field: String, default_val: float) -> float:
	var key: String = String(sound_id)
	if _sound_meta.has(key):
		var entry: Dictionary = _sound_meta[key] as Dictionary
		if entry.has(field):
			return float(entry[field])
	return default_val


func _can_play_now(key: String, cooldown_ms: int) -> bool:
	if cooldown_ms <= 0:
		return true
	var now: int = Time.get_ticks_msec()
	var prev: int = int(_last_play_msec.get(key, -99999))
	if now - prev < cooldown_ms:
		return false
	_last_play_msec[key] = now
	return true


func _acquire_2d_player() -> AudioStreamPlayer:
	for p: AudioStreamPlayer in _pool_2d:
		if not p.playing:
			return p
	return _pool_2d[0] if not _pool_2d.is_empty() else null


func _acquire_3d_player() -> AudioStreamPlayer3D:
	for p: AudioStreamPlayer3D in _pool_3d:
		if not p.playing:
			return p
	return _pool_3d[0] if not _pool_3d.is_empty() else null
