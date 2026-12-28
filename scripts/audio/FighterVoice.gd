class_name FighterVoice
extends AudioStreamPlayer3D
## Boca de un luchador: una sola voz humana por personaje y un solo sonido a la vez.
## Un golpe corta una frase, pero un resoplido nunca tapa un quejido. Las frases en inglés se reparten entre todos los
## rivales para que no hablen dos a la vez ni se repita la misma seguida.

const RANK: Dictionary = {
	&"breath_rival": 0, &"exert_light": 1, &"exert_heavy": 2, &"line": 3, &"pain_light": 4, &"pain_heavy": 5, &"pain_ko": 6,
}
## Lo que piden la IA y el combate -> grupo de frases
const LINES: Dictionary = {
	&"aggro_threat": &"line_threat", &"aggro_charge": &"line_charge", &"aggro_shove": &"line_shove",
	&"line_hurt": &"line_hurt", &"line_player": &"line_player",
}
const LINE_GAP_MSEC: Vector2i = Vector2i(5000, 9000)
const EFFORT_GAP_MSEC: int = 380

static var _next_line_msec: int = 0

var _cast: StringName = &"duro"
var _pitch: float = 1.0
var _rank: int = -1
var _started_msec: int = -10000
var _last_effort_msec: int = -10000
var _pending: Tween = null


func setup(voice_cast: StringName, pitch: float) -> void:
	_cast = voice_cast
	# Más allá de esto una voz grabada deja de sonar humana
	_pitch = clampf(pitch, 0.90, 1.08)
	position = Vector3(0.0, 1.56, 0.0)
	unit_size = 5.0
	max_distance = 24.0
	attenuation_filter_cutoff_hz = 12000.0


## La cola apagada del clip ya no cuenta: la respiración puede volver a entrar.
func is_speaking() -> bool:
	return playing and stream != null and get_playback_position() < stream.get_length() - 0.16


func speak(kind: StringName, volume_offset_db: float = 0.0) -> bool:
	if LINES.has(kind):
		return _say_line(kind, volume_offset_db)
	var rank: int = int(RANK.get(kind, 1))
	var now: int = Time.get_ticks_msec()
	if playing:
		if rank < _rank or (rank == _rank and now - _started_msec < 260):
			return false
	if rank == 1 or rank == 2:
		if now - _last_effort_msec < EFFORT_GAP_MSEC:
			return false
		_last_effort_msec = now
	return _play(_sound_for(kind), rank, volume_offset_db)


## Frase o queja dicha un poco después de lo que la provoca, si para entonces sigue teniendo sentido.
func speak_later(kind: StringName, delay_sec: float, still_valid: Callable) -> void:
	if _pending != null and _pending.is_valid():
		return
	_pending = create_tween()
	_pending.tween_interval(delay_sec)
	_pending.tween_callback(func() -> void:
		if still_valid.is_valid() and bool(still_valid.call()):
			speak(kind)
	)


func _say_line(kind: StringName, volume_offset_db: float) -> bool:
	var now: int = Time.get_ticks_msec()
	if now < _next_line_msec or (playing and _rank >= int(RANK[&"line"])):
		# Sin frase: al embestir o empujar queda al menos el esfuerzo
		return speak(&"exert_heavy", volume_offset_db) if kind == &"aggro_charge" or kind == &"aggro_shove" else false
	if not _play(LINES[kind], int(RANK[&"line"]), volume_offset_db):
		return false
	_next_line_msec = now + int(stream.get_length() * 1000.0) + randi_range(LINE_GAP_MSEC.x, LINE_GAP_MSEC.y)
	return true


func _sound_for(kind: StringName) -> StringName:
	if kind == &"breath_rival":
		return kind
	# El veterano comparte los esfuerzos del rival de 45: solo tiene quejidos propios
	var who: StringName = &"duro" if _cast == &"veterano" and String(kind).begins_with("exert") else _cast
	return StringName("%s_%s" % [who, kind])


func _play(sound_id: StringName, rank: int, volume_offset_db: float) -> bool:
	var picked: AudioStream = SoundManager.get_stream(sound_id)
	if picked == null or not is_inside_tree():
		return false
	stream = picked
	volume_db = SoundManager.get_volume_db(sound_id) + clampf(volume_offset_db, -6.0, 2.0)
	pitch_scale = _pitch * randf_range(0.98, 1.02)
	_rank = rank
	_started_msec = Time.get_ticks_msec()
	play()
	return true
